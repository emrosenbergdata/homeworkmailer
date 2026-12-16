import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/photo_cleanup.dart';
import '../../data/submission_models.dart';
import '../../domain/photo_keeping.dart';
import '../../services/services.dart';
import '../../services/storage_space.dart';
import '../../state/app_state.dart';
import '../export_screen.dart';
import '../theme.dart';
import '../widgets/dialogs.dart';

/// How long photos of sent assignments are kept, how much space they use,
/// and deleting them (spec §8.1).
class PhotoStorageScreen extends StatefulWidget {
  const PhotoStorageScreen({super.key});

  @override
  State<PhotoStorageScreen> createState() => _PhotoStorageScreenState();
}

class _PhotoStorageScreenState extends State<PhotoStorageScreen> {
  late Future<int> _used;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  late Future<StorageSpace?> _space;

  void _measure() {
    final services = context.read<Services>();
    _used = services.images.usedBytes();
    _space = services.storageSpace();
    _sent = _loadSent();
    _usage = Future.wait([_used, _space])
        .then((r) => (r[0]! as int, r[1] as StorageSpace?));
  }

  late Future<(int, StorageSpace?)> _usage;

  /// Sent assignments that still have photos, oldest first, with sizes.
  late Future<List<(Submission, int)>> _sent;

  Future<List<(Submission, int)>> _loadSent() async {
    final images = context.read<Services>().images;
    final sent = await context.read<AppState>().submissions.sentWithPhotos();
    return [for (final s in sent) (s, await images.submissionBytes(s.id))];
  }

  PhotoCleanup get _cleanup => PhotoCleanup(
    context.read<AppState>().submissions,
    context.read<Services>().images,
  );

  Future<void> _done() async {
    await context.read<AppState>().reloadSubmissions();
    if (mounted) setState(() => _busy = false);
    if (mounted) setState(_measure);
  }

  Future<void> _choose(PhotoKeeping keeping) async {
    final state = context.read<AppState>();
    if (keeping == state.photoKeeping || _busy) return;
    setState(() => _busy = true);
    final cleanup = _cleanup;
    final due = await cleanup.due(keeping);
    if (!mounted) return;
    if (due.isNotEmpty) {
      final count = due.length;
      final ok = await confirmAction(
        context,
        title: 'Delete older photos now?',
        message:
            'The photos of $count sent '
            '${count == 1 ? 'assignment are' : 'assignments are'} older than '
            '${keeping.label} and will be deleted now. The list of what you '
            'sent stays.\n\nIf you want to keep them, export them first.',
        confirmLabel: 'Delete and change',
        destructive: true,
      );
      if (!ok || !mounted) {
        setState(() => _busy = false);
        return;
      }
    }
    await state.setPhotoKeeping(keeping);
    final deleted = await cleanup.run(keeping);
    if (!mounted) return;
    if (deleted > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Deleted the photos of $deleted '
            '${deleted == 1 ? 'assignment' : 'assignments'}.',
          ),
        ),
      );
    }
    await _done();
  }

  /// The delete list is open.
  bool _choosing = false;
  final Set<int> _chosen = {};
  final _chooseKey = GlobalKey();

  void _openChooser() {
    setState(() {
      _choosing = true;
      _chosen.clear();
    });
    // Bring the list into view once it's on screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _chooseKey.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 300),
        );
      }
    });
  }

  Future<void> _deleteChosen() async {
    final cleanup = _cleanup;
    final count = _chosen.length;
    final ok = await confirmAction(
      context,
      title: count == 1
          ? 'Delete the photos of 1 assignment?'
          : 'Delete the photos of $count assignments?',
      message:
          'You won’t be able to send ${count == 1 ? 'it' : 'them'} again or '
          'export ${count == 1 ? 'its' : 'their'} photos. The list of what you '
          'sent stays.',
      confirmLabel: 'Delete photos',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    var deleted = 0;
    for (final id in _chosen) {
      if (await cleanup.deletePhotos(id)) deleted++;
    }
    if (!mounted) return;
    final skipped = count - deleted;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          [
            'Deleted the photos of $deleted '
                '${deleted == 1 ? 'assignment' : 'assignments'}.',
            if (skipped > 0)
              '$skipped ${skipped == 1 ? 'is' : 'are'} being sent right now '
                  'and ${skipped == 1 ? 'was' : 'were'} skipped.',
          ].join(' '),
        ),
      ),
    );
    setState(() {
      _choosing = false;
      _chosen.clear();
    });
    await _done();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Photo Storage')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(kGap),
          children: [
            Text(_introText(state.photoKeeping)),
            const SizedBox(height: 8),
            for (final keeping in PhotoKeeping.values)
              Semantics(
                selected: keeping == state.photoKeeping,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  enabled: !_busy,
                  leading: Icon(
                    keeping == state.photoKeeping
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  title: Text(keeping.label),
                  subtitle: keeping == PhotoKeeping.standard
                      ? const Text('Recommended')
                      : null,
                  onTap: () => _choose(keeping),
                ),
              ),
            const SizedBox(height: kGap),
            FutureBuilder<(int, StorageSpace?)>(
              future: _usage,
              builder: (context, snapshot) {
                final data = snapshot.data;
                if (data == null) return const Text('Measuring…');
                final (used, space) = data;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        'Homework photos use ${formatBytes(used)}.',
                        if (space != null)
                          'You have ${formatBytes(space.free)} available.',
                      ].join(' '),
                    ),
                    if (space?.isLow ?? false)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          lowStorageAdvice,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: kGap),
            Text(
              'Photos are kept only on this phone. They are lost if the app '
              'is deleted, the app’s data is cleared, or the phone is lost. '
              'Export the ones you want to keep.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const ExportScreen(showPhotos: true),
                      ),
                    ),
              icon: const Icon(Icons.ios_share),
              label: const Text('Export photos'),
            ),
            const SizedBox(height: 8),
            if (!_choosing)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: _busy ? null : _openChooser,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete photos'),
              )
            else
              FutureBuilder<List<(Submission, int)>>(
                key: _chooseKey,
                future: _sent,
                builder: (context, snapshot) =>
                    _chooser(context, state, snapshot.data),
              ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(kGap),
                child: Center(child: CircularProgressIndicator()),
              ),
          ],
        ),
      ),
    );
  }

  Widget _chooser(
    BuildContext context,
    AppState state,
    List<(Submission, int)>? sent,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    if (sent == null) {
      return const Padding(
        padding: EdgeInsets.all(kGap),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final dates = MaterialLocalizations.of(context);
    final allChosen = sent.isNotEmpty && _chosen.length == sent.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text(
          'Delete',
          style: textTheme.titleMedium?.copyWith(color: colors.error),
        ),
        if (sent.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('There are no photos of sent assignments.'),
          )
        else ...[
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('All photos'),
            value: allChosen
                ? true
                : _chosen.isEmpty
                ? false
                : null,
            tristate: true,
            onChanged: _busy
                ? null
                : (_) => setState(() {
                    if (allChosen) {
                      _chosen.clear();
                    } else {
                      _chosen.addAll(sent.map((e) => e.$1.id));
                    }
                  }),
          ),
          const Divider(height: 1),
          for (final (s, bytes) in sent)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _chosen.contains(s.id),
              onChanged: _busy
                  ? null
                  : (on) => setState(
                      () =>
                          on == true ? _chosen.add(s.id) : _chosen.remove(s.id),
                    ),
              title: Text('${s.className} – ${s.assignmentName}'),
              subtitle: Text(() {
                final lastSent = s.lastSentAt ?? s.sentAt;
                final until = lastSent == null
                    ? null
                    : state.photoKeeping.deleteAfter(lastSent);
                return [
                  formatBytes(bytes),
                  until == null
                      ? 'kept until you delete them'
                      : 'deleted on ${dates.formatMediumDate(until.toLocal())}',
                ].join(' · ');
              }()),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: _busy || _chosen.isEmpty ? null : _deleteChosen,
            icon: const Icon(Icons.delete_outline),
            label: Text(
              _chosen.isEmpty
                  ? 'Delete photos'
                  : 'Delete photos (${_chosen.length})',
            ),
          ),
        ],
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                  _choosing = false;
                  _chosen.clear();
                }),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

String _introText(PhotoKeeping keeping) =>
    'Photos stay on your phone after an assignment is sent in case your '
    'teacher needs it sent again. '
    '${keeping.days == null ? 'Photos are set to be kept until you delete them' : 'Photos are set to be deleted after ${keeping.label}'}'
    ', but you can choose how long to keep them below. Photos that haven’t '
    'been sent are never deleted automatically. If you send an assignment '
    'again, the time starts over.';

/// e.g. "0 MB", "3.4 MB", "1.2 GB".
String formatBytes(int bytes) {
  const mb = 1024 * 1024;
  if (bytes >= 1024 * mb) {
    return '${(bytes / (1024 * mb)).toStringAsFixed(1)} GB';
  }
  final value = bytes / mb;
  return value >= 10 || bytes == 0
      ? '${value.round()} MB'
      : '${value.toStringAsFixed(1)} MB';
}
