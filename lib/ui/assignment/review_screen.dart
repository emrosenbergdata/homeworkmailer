import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/submission_models.dart';
import '../../domain/duplicates.dart';
import '../../domain/submission_validation.dart';
import '../../imaging/page_analyzer.dart';
import '../../imaging/quality.dart';
import '../../state/app_state.dart';
import '../../state/assignment_session.dart';
import '../theme.dart';
import '../widgets/announce.dart';
import '../widgets/class_picker.dart';
import '../widgets/dialogs.dart';
import '../../email/submission_sender.dart';
import '../../services/services.dart';
import 'capture_screen.dart';
import 'crop_screen.dart';
import 'send_messages.dart';
import 'open_assignment.dart';

/// Review pages, fix problems and submit (spec §3.3, §5, §15.1).
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key});

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  bool _sending = false;

  /// Class and name can change until a send starts. Not when it might
  /// already have been sent ("not sure it was sent").
  bool _canEditDetails(Submission s) =>
      !_sending &&
      const {
        SubmissionStatus.draft,
        SubmissionStatus.ready,
        SubmissionStatus.failed,
      }.contains(s.status);

  Future<void> _changeClass() async {
    final session = context.read<AssignmentSession>();
    final picked = await pickClass(
      context,
      title: 'Which class is it for?',
      currentClassId: session.submission.classId,
    );
    if (picked == null || picked.id == session.submission.classId) return;
    await session.changeClass(
      classId: picked.id!,
      className: picked.subjectName,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Moved to ${picked.subjectName}. Check who it goes to below.',
        ),
      ),
    );
  }

  Future<void> _rename() async {
    final session = context.read<AssignmentSession>();
    final name = await _askName(session.submission.assignmentName);
    if (name != null && name != session.submission.assignmentName) {
      await session.rename(name);
    }
  }

  Future<String?> _askName(String current) async {
    final controller = TextEditingController(text: current);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        void save() {
          final name = controller.text.trim();
          if (name.isNotEmpty) Navigator.pop(dialogContext, name);
        }

        return AlertDialog(
          title: const Text('Rename assignment'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Assignment name'),
            onSubmitted: (_) => save(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(onPressed: save, child: const Text('Save')),
          ],
        );
      },
    );
    controller.dispose();
    return result;
  }

  Future<void> _submit({bool afterUncertainResult = false}) async {
    if (_sending) return;
    final state = context.read<AppState>();
    final services = context.read<Services>();
    final session = context.read<AssignmentSession>();
    final account = state.emailAccount;
    final profile = state.profile;
    if (account == null || profile == null) return;

    setState(() => _sending = true);
    final sender = SubmissionSender(
      repository: state.submissions,
      images: services.images,
      provider: services.email,
    );
    final result = await sender.send(
      submission: session.submission,
      account: account,
      profile: profile,
      recipients: state.recipientsFor(session.submission),
      afterUncertainResult: afterUncertainResult,
    );
    await session.refresh();
    await state.reloadSubmissions();
    if (!mounted) return;
    setState(() => _sending = false);

    if (result.alreadyHandled && result.status != SubmissionStatus.sent) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This assignment is already sending.')),
      );
      return;
    }
    if (result.status == SubmissionStatus.sent) {
      announce(context, 'Assignment sent.');
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.check_circle, size: 48),
          title: const Text('Sent'),
          content: Text(
            '$sentMessage\n\n'
            'To: ${session.submission.toRecipients.join(', ')}',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      final message = sendFailureMessage(session.submission.lastError);
      announce(context, 'The assignment was not sent.');
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            result.status == SubmissionStatus.needsAttention
                ? 'Not sure it was sent'
                : 'Not sent',
          ),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _confirmSentByStudent() async {
    final ok = await confirmAction(
      context,
      title: 'Is it in Gmail’s Sent folder?',
      message:
          'Only mark it as sent if you can see this email in the Gmail app '
          'under “Sent”.',
      confirmLabel: 'Yes, mark as sent',
    );
    if (!ok || !mounted) return;
    final state = context.read<AppState>();
    final session = context.read<AssignmentSession>();
    await state.submissions.markSent(session.submission.id);
    await state.reloadSubmissions();
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _speakProblems());
  }

  void _speakProblems() {
    if (!mounted) return;
    final session = context.read<AssignmentSession>();
    final countProblem = pageCountMessage(
      expected: session.expectedPages,
      captured: session.pages.length,
    );
    if (countProblem != null) {
      announce(context, spokenPageCountMessage);
    } else if (session.repeats.isNotEmpty) {
      announce(context, session.repeats.first.message);
    }
  }

  Future<void> _openCamera({SubmissionPage? replacing}) async {
    final session = context.read<AssignmentSession>();
    await Navigator.push(
      context,
      assignmentRoute(
        session,
        CaptureScreen(replacing: replacing, fromReview: true),
      ),
    );
    _speakProblems();
  }

  Future<void> _delete(SubmissionPage page) async {
    final ok = await confirmAction(
      context,
      title: 'Delete page ${page.pageNumber}?',
      message: 'This photo will be deleted.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await context.read<AssignmentSession>().deletePage(page);
  }

  Future<void> _deleteAssignment() async {
    final session = context.read<AssignmentSession>();
    final deleted = await confirmDeleteAssignment(context, session.submission);
    if (deleted && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final session = context.watch<AssignmentSession>();
    final submission = session.submission;
    final pages = session.pages;
    final repeats = session.repeats;
    final schoolClass = state.classById(submission.classId);
    final recipients = state.recipientsFor(submission);
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final validation = validateSubmission(
      expectedPages: submission.expectedPages,
      capturedPages: pages.length,
      repeatMessages: [for (final w in repeats) w.message],
      failedQualityMessages: [
        for (final page in pages)
          for (final issue in page.issues)
            if (issue.isFail) issue.message(page.pageNumber),
      ],
      assignmentName: submission.assignmentName,
      studentName: state.profile?.fullName,
      hasValidTeacherEmail: schoolClass?.hasValidTeacherEmail ?? false,
      emailAccountConnected: state.emailAccountConnected,
    );
    final countMatches = pages.length == submission.expectedPages;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Review'),
        actions: [
          PopupMenuButton<void>(
            tooltip: 'More options',
            itemBuilder: (_) => [
              PopupMenuItem(
                onTap: _deleteAssignment,
                child: const Text('Delete this assignment'),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(kGap),
          children: [
            _DetailRow(
              label: 'Class',
              value: submission.className,
              onTap: _canEditDetails(submission) ? _changeClass : null,
            ),
            const Divider(height: 1),
            _DetailRow(
              label: 'Assignment',
              value: submission.assignmentName,
              onTap: _canEditDetails(submission) ? _rename : null,
            ),
            const Divider(height: 1),
            const SizedBox(height: 8),
            Card(
              color: countMatches
                  ? colors.primaryContainer
                  : colors.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(kGap),
                child: Text(
                  '${pages.length} of ${submission.expectedPages} pages',
                  textAlign: TextAlign.center,
                  style: textTheme.headlineMedium?.copyWith(
                    color: countMatches
                        ? colors.onPrimaryContainer
                        : colors.onErrorContainer,
                  ),
                ),
              ),
            ),
            if (submission.status == SubmissionStatus.failed)
              _StatusCard(
                icon: Icons.error_outline,
                title: 'Not sent',
                message: sendFailureMessage(submission.lastError),
              ),
            if (submission.status == SubmissionStatus.needsAttention)
              _StatusCard(
                icon: Icons.help_outline,
                title: 'Not sure it was sent',
                message: sendFailureMessage(submission.lastError),
                actions: [
                  FilledButton(
                    onPressed: _sending ? null : _confirmSentByStudent,
                    child: const Text('It’s in Sent'),
                  ),
                  OutlinedButton(
                    onPressed: _sending || !validation.canSubmit
                        ? null
                        : () => _submit(afterUncertainResult: true),
                    child: const Text('Send again'),
                  ),
                ],
              ),
            if (!countMatches && pages.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton.icon(
                  onPressed: () => session.setExpectedPages(pages.length),
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(
                    'This assignment has ${pages.length} '
                    '${pages.length == 1 ? 'page' : 'pages'} – change it',
                  ),
                ),
              ),
            if (!validation.canSubmit)
              Card(
                color: colors.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(kGap),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Before you can submit:',
                        style: textTheme.titleMedium?.copyWith(
                          color: colors.onErrorContainer,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final problem in validation.problems)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            '•  $problem',
                            style: TextStyle(color: colors.onErrorContainer),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(kGap),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _RecipientLine(
                      label: 'From',
                      value:
                          state.emailAccount?.email ??
                          'Gmail not connected yet',
                    ),
                    _RecipientLine(
                      label: 'To',
                      value: recipients.to.isEmpty
                          ? 'No teacher email'
                          : recipients.to.join(', '),
                    ),
                    _RecipientLine(
                      label: 'CC',
                      value: recipients.cc.isEmpty
                          ? 'No one'
                          : recipients.cc.join(', '),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: kGap),
            Text('Pages', style: textTheme.titleMedium),
            Text(
              'Tap a photo to see it bigger, crop it or turn it.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < pages.length; i++)
              _PageCard(
                key: ValueKey(pages[i].id),
                page: pages[i],
                index: i,
                pageCount: pages.length,
                repeat: repeats.where((w) => w.pageIndex == i).firstOrNull,
                repeatedBy: [
                  for (final w in repeats)
                    if (w.earlierIndexes.contains(i)) w,
                ],
                onRetake: () => _openCamera(replacing: pages[i]),
                onDelete: () => _delete(pages[i]),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _openCamera(),
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('Add a Page'),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(kGap),
          child: submission.status == SubmissionStatus.needsAttention
              ? const SizedBox.shrink()
              : FilledButton.icon(
                  onPressed: validation.canSubmit && !_sending ? _submit : null,
                  icon: _sending
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                  label: Text(
                    _sending
                        ? 'Sending…'
                        : submission.status == SubmissionStatus.failed
                        ? 'Retry Sending'
                        : 'Submit Assignment',
                  ),
                ),
        ),
      ),
    );
  }
}

class _RecipientLine extends StatelessWidget {
  const _RecipientLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

class _PageCard extends StatelessWidget {
  const _PageCard({
    super.key,
    required this.page,
    required this.index,
    required this.pageCount,
    required this.repeat,
    required this.repeatedBy,
    required this.onRetake,
    required this.onDelete,
  });

  final SubmissionPage page;
  final int index;
  final int pageCount;

  /// This page may repeat earlier pages.
  final RepeatWarning? repeat;

  /// Later pages that may repeat this one.
  final List<RepeatWarning> repeatedBy;
  final VoidCallback onRetake;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final session = context.read<AssignmentSession>();
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final path = session.imagePath(page);
    final showWarnings = !page.qualityAcknowledged;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: () => Navigator.push(
                context,
                assignmentRoute(
                  context.read<AssignmentSession>(),
                  _PhotoViewer(pageId: page.id),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(
                  File(path),
                  width: 90,
                  height: 120,
                  cacheWidth: 240,
                  fit: BoxFit.cover,
                  semanticLabel: 'Photo of page ${page.pageNumber}',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Page ${page.pageNumber}', style: textTheme.titleMedium),
                  if (page.isProcessed)
                    Text(
                      'Cropped and straightened',
                      style: textTheme.bodySmall,
                    ),
                  for (final issue in page.issues)
                    if (issue.isFail || showWarnings)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          issue.message(page.pageNumber),
                          style: TextStyle(
                            color: issue.isFail
                                ? colors.error
                                : colors.tertiary,
                          ),
                        ),
                      ),
                  if (repeat case final w?)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        w.message,
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                  for (final w in repeatedBy)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        w.messageForEarlierPage,
                        style: TextStyle(color: colors.tertiary),
                      ),
                    ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton.icon(
                        onPressed: onRetake,
                        icon: const Icon(Icons.replay),
                        label: Text(
                          repeat == null
                              ? 'Retake'
                              : 'Take page ${page.pageNumber} again',
                        ),
                      ),
                      if (repeat case final w?)
                        TextButton.icon(
                          onPressed: () => session.keepPage(w),
                          icon: const Icon(Icons.done),
                          label: Text(
                            'Keep page ${page.pageNumber} – not a repeat',
                          ),
                        ),
                      if (page.hasWarnings &&
                          !page.hasFailedQuality &&
                          showWarnings)
                        TextButton.icon(
                          onPressed: () => session.acknowledgeQuality(page),
                          icon: const Icon(Icons.check),
                          label: const Text('Looks fine'),
                        ),
                      _PageEditMenu(page: page),
                      IconButton(
                        tooltip: 'Move page up',
                        onPressed: index == 0
                            ? null
                            : () => session.movePage(index, index - 1),
                        icon: const Icon(Icons.arrow_upward),
                      ),
                      IconButton(
                        tooltip: 'Move page down',
                        onPressed: index == pageCount - 1
                            ? null
                            : () => session.movePage(index, index + 1),
                        icon: const Icon(Icons.arrow_downward),
                      ),
                      IconButton(
                        tooltip: 'Delete page',
                        onPressed: onDelete,
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _PageEdit { crop, rotate, useOriginal, useProcessed }

/// Crop, turn, or switch between the cleaned-up page and the photo as taken.
/// Crops, turns or switches [page]'s image, from the card's menu or the
/// enlarged photo. New problems are spoken; they also show on the card.
Future<void> _editPage(
  BuildContext context,
  SubmissionPage page,
  _PageEdit edit,
) async {
  final session = context.read<AssignmentSession>();
  final messenger = ScaffoldMessenger.of(context);
  final say = announcer(context);
  // Problems that appeared with the change are spoken; they also show on
  // the page's card. Warnings that went away are just gone.
  void sayNew(List<QualityIssue> added) {
    if (added.isNotEmpty) say(added.first.message(page.pageNumber));
  }

  try {
    switch (edit) {
      case _PageEdit.crop:
        final corners = await Navigator.push<PageCorners>(
          context,
          MaterialPageRoute(
            builder: (_) => CropScreen(
              imagePath: session.originalImagePath(page),
              pageNumber: page.pageNumber,
              initial: page.corners,
            ),
          ),
        );
        if (corners != null) sayNew(await session.crop(page, corners));
      case _PageEdit.rotate:
        await session.rotate(page);
      case _PageEdit.useOriginal:
        sayNew(await session.setUseOriginal(page, true));
      case _PageEdit.useProcessed:
        sayNew(await session.setUseOriginal(page, false));
    }
  } on Object {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('That didn’t work. The page wasn’t changed.'),
      ),
    );
  }
}

class _PageEditMenu extends StatelessWidget {
  const _PageEditMenu({required this.page});

  final SubmissionPage page;

  Future<void> _choose(BuildContext context, _PageEdit edit) =>
      _editPage(context, page, edit);

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_PageEdit>(
      tooltip: 'Crop or turn page',
      icon: const Icon(Icons.crop_rotate),
      onSelected: (edit) => _choose(context, edit),
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: _PageEdit.crop,
          child: ListTile(leading: Icon(Icons.crop), title: Text('Crop')),
        ),
        const PopupMenuItem(
          value: _PageEdit.rotate,
          child: ListTile(
            leading: Icon(Icons.rotate_right),
            title: Text('Turn right'),
          ),
        ),
        if (page.processedPath != null)
          page.useOriginal
              ? const PopupMenuItem(
                  value: _PageEdit.useProcessed,
                  child: ListTile(
                    leading: Icon(Icons.auto_fix_high),
                    title: Text('Use cropped page'),
                  ),
                )
              : const PopupMenuItem(
                  value: _PageEdit.useOriginal,
                  child: ListTile(
                    leading: Icon(Icons.photo),
                    title: Text('Use photo as taken'),
                  ),
                ),
      ],
    );
  }
}

/// One page, big, with the same edits as the card's menu along the bottom.
class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({required this.pageId});

  final int pageId;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AssignmentSession>();
    final page = session.pages.where((p) => p.id == pageId).firstOrNull;
    if (page == null) {
      // Deleted or retaken meanwhile.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.maybePop(context);
      });
      return const Scaffold(backgroundColor: Colors.black);
    }
    final busy = session.isProcessing;
    Widget action(IconData icon, String label, _PageEdit edit) => TextButton(
      style: TextButton.styleFrom(foregroundColor: Colors.white),
      onPressed: busy ? null : () => _editPage(context, page, edit),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon), const SizedBox(height: 4), Text(label)],
      ),
    );

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text('Page ${page.pageNumber}'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: Stack(
        children: [
          InteractiveViewer(
            maxScale: 5,
            child: Center(
              child: Image.file(
                File(session.imagePath(page)),
                key: ValueKey(session.imagePath(page)),
                cacheWidth: 2000,
              ),
            ),
          ),
          if (busy) const Center(child: CircularProgressIndicator()),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              action(Icons.crop, 'Crop', _PageEdit.crop),
              action(Icons.rotate_right, 'Turn right', _PageEdit.rotate),
              if (page.processedPath != null)
                page.useOriginal
                    ? action(
                        Icons.auto_fix_high,
                        'Use cropped',
                        _PageEdit.useProcessed,
                      )
                    : action(
                        Icons.photo,
                        'Use as taken',
                        _PageEdit.useOriginal,
                      ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.icon,
    required this.title,
    required this.message,
    this.actions = const [],
  });

  final IconData icon;
  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(kGap),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: colors.onErrorContainer),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: textTheme.titleMedium?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(message, style: TextStyle(color: colors.onErrorContainer)),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: actions),
            ],
          ],
        ),
      ),
    );
  }
}

/// A "Class" or "Assignment" row at the top of the Review screen, like a
/// row in the phone's settings. Shows an arrow when it can be changed.
class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value, this.onTap});

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      title: Text(
        label,
        style: textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      subtitle: Text(value, style: textTheme.titleLarge),
      trailing: onTap == null ? null : const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
