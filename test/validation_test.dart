import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/domain/submission_validation.dart';

ValidationResult check({
  int expected = 3,
  int captured = 3,
  List<String> duplicates = const [],
  List<String> failed = const [],
  String name = 'Worksheet',
  String? student = 'Sam Lee',
  bool teacher = true,
  bool account = true,
}) =>
    validateSubmission(
      expectedPages: expected,
      capturedPages: captured,
      unresolvedDuplicateMessages: duplicates,
      failedQualityMessages: failed,
      assignmentName: name,
      studentName: student,
      hasValidTeacherEmail: teacher,
      emailAccountConnected: account,
    );

void main() {
  test('expected 3 / captured 3 passes', () {
    final r = check();
    expect(r.canSubmit, isTrue);
    expect(r.pageCountProblem, isNull);
  });

  test('expected 3 / captured 2 blocks with the spec wording', () {
    final r = check(captured: 2);
    expect(r.canSubmit, isFalse);
    expect(
      r.pageCountProblem,
      'The number of pages does not match. You expected 3 pages but captured '
      '2. Please photograph the missing page(s).',
    );
  });

  test('expected 3 / captured 4 blocks with the spec wording', () {
    final r = check(captured: 4);
    expect(r.canSubmit, isFalse);
    expect(r.pageCountProblem, endsWith('Please review the extra page(s).'));
  });

  test('spoken message is exactly as specified', () {
    expect(
      spokenPageCountMessage,
      'The number of pages does not match. Please check your assignment.',
    );
  });

  test('zero pages asks for at least one page', () {
    final r = check(captured: 0);
    expect(r.problems.first, 'Photograph at least one page.');
  });

  test('each other condition blocks submission', () {
    expect(check(duplicates: ['Pages 1 and 2 may be duplicates.']).canSubmit,
        isFalse);
    expect(check(failed: ['Page 2 is too dark.']).canSubmit, isFalse);
    expect(check(name: ' ').canSubmit, isFalse);
    expect(check(student: null).canSubmit, isFalse);
    expect(check(teacher: false).canSubmit, isFalse);
    expect(check(account: false).canSubmit, isFalse);
  });
}
