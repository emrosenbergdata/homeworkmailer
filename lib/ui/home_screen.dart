import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/submission_models.dart';
import '../state/app_state.dart';
import 'assignment/new_assignment_screen.dart';
import 'assignment/open_assignment.dart';
import 'history_screen.dart';
import 'settings/classes_screen.dart';
import 'settings/email_account_screen.dart';
import 'settings/profile_screen.dart';
import 'settings/settings_screen.dart';
import 'widgets/low_storage_warning.dart';
import 'theme.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static void _open(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
  }

  void _fix(BuildContext context, SetupIssue issue) {
    switch (issue) {
      case SetupIssue.profile:
        _open(context, const ProfileScreen());
      case SetupIssue.emailAccount:
        _open(context, const EmailAccountScreen());
      case SetupIssue.teacherEmail:
        _open(context, const ClassesScreen());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final issues = state.setupIssues;
    final classes = state.activeClasses;
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('HomeworkMailer'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: () => _open(context, const SettingsScreen()),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(kGap),
          children: [
            if (state.profile != null)
              Padding(
                padding: const EdgeInsets.only(bottom: kGap),
                child: Text(
                  'Hi, ${state.profile!.firstName}!',
                  style: textTheme.headlineSmall,
                ),
              ),
            const LowStorageWarning(padding: EdgeInsets.only(bottom: kGap)),
            if (issues.isNotEmpty)
              Card(
                color: colors.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Text(
                          'Before you can send assignments:',
                          style: textTheme.titleMedium?.copyWith(
                            color: colors.onErrorContainer,
                          ),
                        ),
                      ),
                      for (final issue in issues)
                        ListTile(
                          leading: Icon(
                            Icons.error_outline,
                            color: colors.onErrorContainer,
                          ),
                          title: Text(
                            issue.message,
                            style: TextStyle(color: colors.onErrorContainer),
                          ),
                          trailing: Icon(
                            Icons.chevron_right,
                            color: colors.onErrorContainer,
                          ),
                          onTap: () => _fix(context, issue),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: kGap),
            FilledButton.icon(
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Submit an Assignment'),
              onPressed: () => _open(context, const NewAssignmentScreen()),
            ),
            if (state.unsentSubmissions.isNotEmpty) ...[
              const SizedBox(height: kGap * 1.5),
              Text('Not sent yet', style: textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final s in state.unsentSubmissions)
                Card(
                  child: ListTile(
                    leading: Icon(
                      switch (s.status) {
                        SubmissionStatus.failed => Icons.error_outline,
                        SubmissionStatus.needsAttention => Icons.help_outline,
                        _ => Icons.pending_actions_outlined,
                      },
                      color:
                          s.status == SubmissionStatus.failed ||
                              s.status == SubmissionStatus.needsAttention
                          ? colors.error
                          : null,
                    ),
                    title: Text('${s.className} – ${s.assignmentName}'),
                    subtitle: Text(switch (s.status) {
                      SubmissionStatus.failed => 'Not sent – tap to retry',
                      SubmissionStatus.needsAttention =>
                        'Not sure it was sent – tap to check',
                      _ =>
                        '${s.pageCount} of ${s.expectedPages} pages photographed',
                    }),
                    onTap: () => openAssignment(context, s.id),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Delete ${s.assignmentName}',
                      onPressed: () => confirmDeleteAssignment(context, s),
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.history),
              label: const Text('Sent Assignments'),
              onPressed: () => _open(context, const HistoryScreen()),
            ),
            const SizedBox(height: kGap * 1.5),
            Text('Your classes', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            if (classes.isEmpty)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.add),
                  title: const Text('Add your first class'),
                  onTap: () => _open(context, const ClassesScreen()),
                ),
              ),
            for (final c in classes)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.school_outlined),
                  title: Text(c.subjectName),
                  subtitle: c.hasValidTeacherEmail
                      ? Text(c.teacherName ?? c.teacherEmail!)
                      : Text(
                          'Needs a teacher email',
                          style: TextStyle(color: colors.error),
                        ),
                  onTap: () => ClassesScreen.openEditor(context, c),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
