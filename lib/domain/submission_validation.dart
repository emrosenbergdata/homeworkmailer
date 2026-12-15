/// The validation gate for the Submit Assignment button (spec §5.1, §5.3).
library;

/// Spoken when the page count doesn't match (spec §6: exact wording).
const spokenPageCountMessage =
    'The number of pages does not match. Please check your assignment.';

/// On-screen page-count message (spec §5.1: exact wording), or null if the
/// count matches.
String? pageCountMessage({required int expected, required int captured}) {
  if (captured < expected) {
    return 'The number of pages does not match. You expected $expected pages '
        'but captured $captured. Please photograph the missing page(s).';
  }
  if (captured > expected) {
    return 'The number of pages does not match. You expected $expected pages '
        'but captured $captured. Please review the extra page(s).';
  }
  return null;
}

class ValidationResult {
  const ValidationResult({required this.problems, this.pageCountProblem});

  /// Everything that blocks sending, in the order to show it.
  final List<String> problems;

  /// The page-count part of [problems], if any (it's also spoken aloud).
  final String? pageCountProblem;

  bool get canSubmit => problems.isEmpty;
}

ValidationResult validateSubmission({
  required int expectedPages,
  required int capturedPages,
  required List<String> unresolvedDuplicateMessages,
  required List<String> failedQualityMessages,
  required String assignmentName,
  required String? studentName,
  required bool hasValidTeacherEmail,
  required bool emailAccountConnected,
}) {
  final pageCount = pageCountMessage(
    expected: expectedPages,
    captured: capturedPages,
  );
  return ValidationResult(
    pageCountProblem: pageCount,
    problems: [
      if (capturedPages == 0) 'Photograph at least one page.' else ?pageCount,
      for (final message in unresolvedDuplicateMessages)
        '$message Retake one of them, or tap “Keep both” if they really are '
            'different pages.',
      ...failedQualityMessages,
      if (assignmentName.trim().isEmpty) 'Enter the assignment name.',
      if (studentName == null || studentName.trim().isEmpty)
        'Add the student’s name in Settings.',
      if (!hasValidTeacherEmail)
        'This class needs a teacher email address. Add it in Settings.',
      if (!emailAccountConnected)
        'Connect the student’s Gmail account in Settings (coming in the '
            'next version).',
    ],
  );
}
