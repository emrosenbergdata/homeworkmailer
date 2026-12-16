import 'dart:io';
import 'dart:isolate';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../data/image_store.dart';
import '../data/submission_models.dart';
import '../export/history_export.dart';
import '../export/photo_export.dart';
import '../services/services.dart';
import '../state/app_state.dart';
import 'history_screen.dart' show formatWhen;
import 'theme.dart';

/// Save or share the submission history (CSV or PDF) and assignment photos
/// (ZIP) through the phone's Share screen (spec §8).
class ExportScreen extends StatefulWidget {
  const ExportScreen({super.key, this.showPhotos = false});

  /// Put the Photos part first (when coming from Photo Storage).
  final bool showPhotos;

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  late Future<List<Submission>> _all;
  DateTimeRange? _dates;
  bool _sentOnly = false;
  final Set<int> _chosen = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _all = context.read<AppState>().submissions.listAll();
  }

  HistoryFilter get _filter =>
      HistoryFilter(from: _dates?.start, to: _dates?.end, sentOnly: _sentOnly);

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _dates,
      helpText: 'Which dates?',
    );
    if (picked != null) setState(() => _dates = picked);
  }

  void _tell(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _exportHistory({required bool pdf}) async {
    final state = context.read<AppState>();
    final services = context.read<Services>();
    setState(() => _busy = true);
    try {
      final rows = filterHistory(await _all, _filter);
      if (rows.isEmpty) {
        _tell('No assignments match these choices.');
        return;
      }
      final now = DateTime.now();
      final folder = await services.exportFolder();
      final path = p.join(
        folder.path,
        'HomeworkMailer history ${exportDate(now)}.${pdf ? 'pdf' : 'csv'}',
      );
      final bytes = pdf
          ? await historyPdf(
              rows,
              filter: _filter,
              createdAt: now,
              studentName: state.profile?.fullName,
            )
          : historyCsvBytes(rows);
      await File(path).writeAsBytes(bytes, flush: true);
      await services.share(
        [path],
        subject: 'HomeworkMailer history',
        text: historyExportNote,
      );
    } on Object {
      if (mounted) _tell('The export didn’t work. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportPhotos(List<Submission> withPhotos) async {
    setState(() => _busy = true);
    await sharePhotos(context, [
      for (final s in withPhotos)
        if (_chosen.contains(s.id)) s,
    ]);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final dates = _dates;
    return Scaffold(
      appBar: AppBar(title: const Text('Export')),
      body: SafeArea(
        child: FutureBuilder<List<Submission>>(
          future: _all,
          builder: (context, snapshot) {
            final all = snapshot.data;
            if (all == null) {
              return const Center(child: CircularProgressIndicator());
            }
            final withPhotos = [
              for (final s in all)
                if (s.hasPhotos) s,
            ];
            final listSection = <Widget>[
              Text('Assignment list', style: textTheme.titleMedium),
              const SizedBox(height: 4),
              const Text(
                'A list of your assignments: when they were sent, who '
                'they went to, and how many pages they had. No photos.',
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.date_range),
                title: const Text('Dates'),
                subtitle: Text(
                  dates == null
                      ? 'All dates'
                      : '${MaterialLocalizations.of(context).formatMediumDate(dates.start)}'
                            ' to '
                            '${MaterialLocalizations.of(context).formatMediumDate(dates.end)}',
                ),
                trailing: dates == null
                    ? const Icon(Icons.chevron_right)
                    : IconButton(
                        tooltip: 'Show all dates',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => _dates = null),
                      ),
                onTap: _busy ? null : _pickDates,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Sent assignments only'),
                subtitle: const Text(
                  'Turn off to also list ones that weren’t sent.',
                ),
                value: _sentOnly,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _sentOnly = value),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _busy ? null : () => _exportHistory(pdf: false),
                icon: const Icon(Icons.table_chart_outlined),
                label: const Text('Spreadsheet (CSV)'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _exportHistory(pdf: true),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('Report to print (PDF)'),
              ),
              const SizedBox(height: 4),
              Text(historyExportNote, style: textTheme.bodySmall),
            ];
            final photoSection = <Widget>[
              Text('Photos', style: textTheme.titleMedium),
              const SizedBox(height: 4),
              const Text(
                'Put the photos of one or more assignments into one ZIP '
                'file, with the pages in order. Good for keeping a copy '
                'of important work.',
              ),
              if (withPhotos.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('There are no photos on this phone yet.'),
                )
              else ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            if (_chosen.length == withPhotos.length) {
                              _chosen.clear();
                            } else {
                              _chosen.addAll(withPhotos.map((s) => s.id));
                            }
                          }),
                    child: Text(
                      _chosen.length == withPhotos.length
                          ? 'Choose none'
                          : 'Choose all',
                    ),
                  ),
                ),
                for (final s in withPhotos)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _chosen.contains(s.id),
                    onChanged: _busy
                        ? null
                        : (on) => setState(
                            () => on == true
                                ? _chosen.add(s.id)
                                : _chosen.remove(s.id),
                          ),
                    title: Text('${s.className} – ${s.assignmentName}'),
                    subtitle: Text(
                      '${s.pageCount} '
                      '${s.pageCount == 1 ? 'page' : 'pages'} · '
                      '${s.status == SubmissionStatus.sent ? 'Sent ${formatWhen(context, s.sentAt)}' : 'Not sent'}',
                    ),
                  ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _busy || _chosen.isEmpty
                      ? null
                      : () => _exportPhotos(withPhotos),
                  icon: const Icon(Icons.folder_zip_outlined),
                  label: Text(
                    _chosen.isEmpty
                        ? 'Export photos (ZIP)'
                        : 'Export photos (${_chosen.length})',
                  ),
                ),
              ],
              const SizedBox(height: 4),
              Text(
                'Photos are kept only on this phone. They are lost if the '
                'app is deleted or the phone is lost, so export the ones '
                'you want to keep.',
                style: textTheme.bodySmall,
              ),
            ];
            return ListView(
              padding: const EdgeInsets.all(kGap),
              children: [
                if (widget.showPhotos) ...[
                  ...photoSection,
                  const Divider(height: kGap * 2),
                  ...listSection,
                ] else ...[
                  ...listSection,
                  const Divider(height: kGap * 2),
                  ...photoSection,
                ],
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.all(kGap),
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Writes the ZIP off the main thread: photos can add up to many megabytes.
/// A separate function so only these values are sent to the other thread.
Future<PhotoExportResult> _zipInBackground(
  List<PhotoExportItem> items,
  String zipPath,
  String imageRoot,
) => Isolate.run(
  () =>
      writePhotoZip(items, zipPath, ImageStore(Directory(imageRoot)).absolute),
);

/// Puts the photos of [submissions] in a ZIP and opens the Share screen.
Future<void> sharePhotos(
  BuildContext context,
  List<Submission> submissions,
) async {
  final repo = context.read<AppState>().submissions;
  final services = context.read<Services>();
  final messenger = ScaffoldMessenger.of(context);
  void tell(String message) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  try {
    final items = [
      for (final s in submissions) PhotoExportItem(s, await repo.pages(s.id)),
    ];
    final folder = await services.exportFolder();
    final name = submissions.length == 1
        ? '${submissions.single.className} - '
              '${submissions.single.assignmentName} photos'
        : 'HomeworkMailer photos ${exportDate(DateTime.now())}';
    final zipPath = p.join(folder.path, '${safeFileName(name)}.zip');
    final result = await _zipInBackground(
      items,
      zipPath,
      services.images.root.path,
    );
    if (result.photos == 0) {
      tell('These photos are no longer on this phone.');
      return;
    }
    if (result.missing > 0) {
      tell(
        '${result.missing} ${result.missing == 1 ? 'page is' : 'pages are'} '
        'no longer on this phone and ${result.missing == 1 ? 'was' : 'were'} '
        'left out.',
      );
    }
    await services.share(
      [zipPath],
      subject: 'Homework photos',
      text: 'Homework photos from HomeworkMailer.',
    );
  } on Object {
    tell('The export didn’t work. Please try again.');
  }
}
