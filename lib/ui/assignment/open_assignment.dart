import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/submission_models.dart';
import '../../services/services.dart';
import '../../state/app_state.dart';
import '../../state/assignment_session.dart';
import '../widgets/dialogs.dart';
import 'capture_screen.dart';
import 'review_screen.dart';

/// Wraps [screen] so it can read the assignment [session].
Route<void> assignmentRoute(AssignmentSession session, Widget screen) =>
    MaterialPageRoute<void>(
      builder: (_) =>
          ChangeNotifierProvider.value(value: session, child: screen),
    );

/// Opens a saved assignment: the camera if pages are still missing,
/// otherwise the review screen.
Future<void> openAssignment(
  BuildContext context,
  int submissionId, {
  bool replaceCurrent = false,
}) async {
  final state = context.read<AppState>();
  final session = await AssignmentSession.open(
    submissionId,
    repository: state.submissions,
    services: context.read<Services>(),
  );
  if (!context.mounted) return;
  final route = assignmentRoute(
    session,
    session.pages.length < session.expectedPages
        ? const CaptureScreen()
        : const ReviewScreen(),
  );
  final navigator = Navigator.of(context);
  await (replaceCurrent
      ? navigator.pushReplacement(route)
      : navigator.push(route));
  await state.reloadSubmissions();
}

/// Asks, then deletes an unsent assignment and its photos.
Future<bool> confirmDeleteAssignment(
  BuildContext context,
  Submission submission,
) async {
  final ok = await confirmAction(
    context,
    title: 'Delete this assignment?',
    message:
        '“${submission.assignmentName}” and its photos will be deleted '
        'from this phone. It hasn’t been sent.',
    confirmLabel: 'Delete',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  final state = context.read<AppState>();
  await state.submissions.delete(submission.id);
  if (!context.mounted) return false;
  await context.read<Services>().images.deleteSubmissionImages(submission.id);
  await state.reloadSubmissions();
  return true;
}
