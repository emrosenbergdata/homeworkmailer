import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/photo_cleanup.dart';
import '../data/submission_models.dart';
import '../domain/email_composition.dart';
import '../email/email_provider.dart';
import '../email/submission_sender.dart';
import '../services/services.dart';
import '../state/app_state.dart';
import 'assignment/open_assignment.dart';
import 'assignment/send_messages.dart';
import 'export_screen.dart';
import 'theme.dart';
import 'widgets/announce.dart';
import 'widgets/class_picker.dart';
import 'widgets/dialogs.dart';

const _receiptNote =
    'This is a record of what HomeworkMailer handed to Gmail. It doesn’t '
    'show whether the teacher received or read an email.';

/// Sent assignments, newest first (spec §8).
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<Submission>> _sent;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => _sent = context.read<AppState>().submissions.listSent();

  Future<void> _open(Submission s) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SentAssignmentScreen(submissionId: s.id),
      ),
    );
    if (mounted) setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sent Assignments'),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const ExportScreen()),
            ),
            icon: const Icon(Icons.ios_share),
            label: const Text('Export'),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<List<Submission>>(
          future: _sent,
          builder: (context, snapshot) {
            final sent = snapshot.data;
            if (sent == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (sent.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(kGap),
                child: Text('Nothing has been sent yet.'),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(kGap),
              children: [
                for (final s in sent)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.mark_email_read_outlined),
                      title: Text('${s.className} – ${s.assignmentName}'),
                      subtitle: Text(
                        [
                          'Sent ${formatWhen(context, s.sentAt)}',
                          if (s.resendCount == 1) 'resent once',
                          if (s.resendCount > 1) 'resent ${s.resendCount}×',
                          if (s.photosDeletedAt != null) 'photos deleted',
                        ].join(' · '),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _open(s),
                    ),
                  ),
                const SizedBox(height: kGap),
                Text(
                  _receiptNote,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Details of one sent assignment, every time it was sent, and "Send again"
/// for when the teacher lost it.
class SentAssignmentScreen extends StatefulWidget {
  const SentAssignmentScreen({super.key, required this.submissionId});

  final int submissionId;

  @override
  State<SentAssignmentScreen> createState() => _SentAssignmentScreenState();
}

class _SentAssignmentScreenState extends State<SentAssignmentScreen> {
  Submission? _submission;
  List<SendRecord> _log = const [];
  bool _sending = false;
  bool _exporting = false;

  /// It went to the wrong class: makes an unsent copy with the same photos
  /// for the right class and opens it for checking and sending.
  Future<void> _sendToOtherClass() async {
    final s = _submission!;
    final state = context.read<AppState>();
    final images = context.read<Services>().images;
    final picked = await pickClass(
      context,
      title: 'Which class should it go to?',
      currentClassId: s.classId,
    );
    if (picked == null || !mounted) return;
    if (picked.id == s.classId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'That’s the class it was sent to. To send it there again, use '
            '“Send again”.',
          ),
        ),
      );
      return;
    }
    final ok = await confirmAction(
      context,
      title: 'Send it to ${picked.subjectName}?',
      message:
          'A copy of “${s.assignmentName}” with the same photos will open. '
          'Check it, then tap “Submit Assignment” to send it to '
          '${picked.teacherEmail}.\n\nThe email that already went to '
          '${s.toRecipients.join(', ')} can’t be taken back.',
      confirmLabel: 'Make a copy',
    );
    if (!ok || !mounted) return;

    setState(() => _sending = true);
    final repo = state.submissions;
    final pages = await repo.pages(s.id);
    final newId = await repo.copyToClass(
      s.id,
      classId: picked.id!,
      className: picked.subjectName,
      pathFor: images.pathInSubmission,
    );
    try {
      await images.copyInto(newId, {
        for (final page in pages) ...[page.originalPath, ?page.processedPath],
      });
    } on Object {
      // Leave nothing half-made behind; the sent assignment is untouched.
      await repo.delete(newId);
      await images.deleteSubmissionImages(newId);
      if (mounted) {
        setState(() => _sending = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The copy couldn’t be made. Please try again.'),
          ),
        );
      }
      return;
    }
    await state.reloadSubmissions();
    if (!mounted) return;
    setState(() => _sending = false);
    await openAssignment(context, newId);
    await _load();
  }

  Future<void> _deletePhotos() async {
    final state = context.read<AppState>();
    final images = context.read<Services>().images;
    final ok = await confirmAction(
      context,
      title: 'Delete this assignment’s photos?',
      message:
          'You won’t be able to send it again or export its photos. The '
          'record of when it was sent stays.',
      confirmLabel: 'Delete photos',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final deleted = await PhotoCleanup(
      state.submissions,
      images,
    ).deletePhotos(widget.submissionId);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          deleted
              ? 'Photos deleted.'
              : 'The photos can’t be deleted while it’s being sent.',
        ),
      ),
    );
  }

  Future<void> _exportPhotos() async {
    setState(() => _exporting = true);
    await sharePhotos(context, [_submission!]);
    if (mounted) setState(() => _exporting = false);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = context.read<AppState>().submissions;
    final submission = await repo.get(widget.submissionId);
    final log = await repo.sendLog(widget.submissionId);
    if (!mounted) return;
    setState(() {
      _submission = submission;
      _log = log;
    });
  }

  DateTime? get _firstSentAt =>
      _log.isNotEmpty ? _log.first.sentAt : _submission?.sentAt;

  Future<void> _sendAgain() async {
    final s = _submission!;
    final state = context.read<AppState>();
    final services = context.read<Services>();
    final account = state.emailAccount;
    final profile = state.profile;
    final firstSentAt = _firstSentAt;
    if (account == null || profile == null || firstSentAt == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Connect the student’s Gmail in Settings first.'),
        ),
      );
      return;
    }

    final differentSender =
        s.senderEmail != null && s.senderEmail != account.email;
    final ok = await confirmAction(
      context,
      title: 'Send this assignment again?',
      message: [
        'You first sent it on ${longDate(firstSentAt)}.',
        'To: ${s.toRecipients.join(', ')}',
        if (s.ccRecipients.isNotEmpty) 'CC: ${s.ccRecipients.join(', ')}',
        if (differentSender)
          'It will be sent from ${account.email} (the first time it was '
              'sent from ${s.senderEmail}).',
        'The teacher will get a second copy. The subject will start with '
            '“Resent:” and the email will say it’s being sent again.',
      ].join('\n\n'),
      confirmLabel: 'Send again',
    );
    if (!ok || !mounted) return;

    setState(() => _sending = true);
    final result =
        await SubmissionSender(
          repository: state.submissions,
          images: services.images,
          provider: services.email,
        ).resend(
          submission: s,
          account: account,
          profile: profile,
          firstSentAt: firstSentAt,
        );
    await _load();
    if (!mounted) return;
    setState(() => _sending = false);

    final String title;
    final String message;
    if (result.alreadyHandled) {
      title = 'Already sending';
      message = 'This assignment is already being sent again.';
    } else if (result.failure == null) {
      title = 'Sent again';
      message = sentMessage;
      announce(context, 'Assignment sent again.');
    } else if (result.photosMissing) {
      title = 'Not sent';
      message =
          'The photos for this assignment are no longer on this phone, so it '
          'can’t be sent again.';
    } else {
      title = result.failure == SendFailure.ambiguous
          ? 'Not sure it was sent'
          : 'Not sent';
      message = sendFailureMessage(result.failure!.name)
          .replaceAll('“Retry Sending”', '“Send again”');
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _submission;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Sent Assignment')),
      body: SafeArea(
        child: s == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(kGap),
                children: [
                  Text(
                    '${s.className} – ${s.assignmentName}',
                    style: textTheme.headlineSmall,
                  ),
                  const SizedBox(height: kGap),
                  _Detail('From', s.senderEmail ?? '–'),
                  _Detail('To', s.toRecipients.join(', ')),
                  _Detail(
                    'CC',
                    s.ccRecipients.isEmpty
                        ? 'No one'
                        : s.ccRecipients.join(', '),
                  ),
                  _Detail('Pages', '${s.pageCount}'),
                  const SizedBox(height: kGap),
                  Text('Sent', style: textTheme.titleMedium),
                  const SizedBox(height: 4),
                  for (final record in _log)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        record.isResend ? Icons.replay : Icons.send_outlined,
                      ),
                      title: Text(
                        '${record.isResend ? 'Sent again' : 'Sent'} '
                        '${formatWhen(context, record.sentAt)}',
                      ),
                      subtitle: Text(
                        record.providerMessageId == null
                            ? 'Marked as sent by the student'
                            : 'Accepted by Gmail',
                      ),
                    ),
                  const SizedBox(height: kGap),
                  _Detail('Photos', _photoStatus(context, s)),
                  const SizedBox(height: kGap),
                  if (s.hasPhotos) ...[
                    FilledButton.tonalIcon(
                      onPressed: _sending ? null : _sendAgain,
                      icon: _sending
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.forward_to_inbox),
                      label: Text(_sending ? 'Sending…' : 'Send again'),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Use this if the teacher says they didn’t get it.',
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: kGap),
                    OutlinedButton.icon(
                      onPressed: _sending || _exporting
                          ? null
                          : _sendToOtherClass,
                      icon: const Icon(Icons.swap_horiz),
                      label: const Text('Send to a different class'),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Use this if it went to the wrong class.',
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: kGap),
                    OutlinedButton.icon(
                      onPressed: _exporting || _sending ? null : _exportPhotos,
                      icon: const Icon(Icons.folder_zip_outlined),
                      label: Text(
                        _exporting ? 'Exporting…' : 'Export photos (ZIP)',
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Save a copy of this assignment’s photos, for example '
                      'to Google Drive.',
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      onPressed: _exporting || _sending ? null : _deletePhotos,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Delete photos'),
                    ),
                  ] else
                    Text(
                      'The photos are no longer on this phone, so it can’t be '
                      'sent again from here. If the teacher needs it, look in '
                      'Gmail’s Sent folder and forward the email.',
                      style: textTheme.bodySmall,
                    ),
                  const SizedBox(height: kGap),
                  Text(_receiptNote, style: textTheme.bodySmall),
                ],
              ),
      ),
    );
  }
}

/// Whether the photos are still on the phone, and until when.
String _photoStatus(BuildContext context, Submission s) {
  final deleted = s.photosDeletedAt;
  if (deleted != null) {
    return 'Deleted ${MaterialLocalizations.of(context).formatMediumDate(deleted.toLocal())}';
  }
  final lastSent = s.lastSentAt ?? s.sentAt;
  final until = lastSent == null
      ? null
      : context.read<AppState>().photoKeeping.deleteAfter(lastSent);
  return until == null
      ? 'On this phone until you delete them'
      : 'On this phone until '
            '${MaterialLocalizations.of(context).formatMediumDate(until.toLocal())}';
}

/// Local date and time, e.g. "Dec 15, 2026, 3:45 PM".
String formatWhen(BuildContext context, DateTime? when) {
  if (when == null) return '–';
  final local = when.toLocal();
  final l = MaterialLocalizations.of(context);
  return '${l.formatMediumDate(local)}, '
      '${l.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

class _Detail extends StatelessWidget {
  const _Detail(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label: ',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          TextSpan(text: value),
        ],
      ),
    ),
  );
}
