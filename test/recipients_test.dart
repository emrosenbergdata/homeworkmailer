import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/domain/recipients.dart';

void main() {
  test('primary teacher goes in To, never CC', () {
    final r = buildRecipients(
      primaryTeacher: 'teacher@school.org',
      globalCc: ['Teacher@School.org', 'mom@gmail.com'],
    );
    expect(r.to, ['teacher@school.org']);
    expect(r.cc, ['mom@gmail.com']);
  });

  test('global, class and per-assignment CC lists are combined in order', () {
    final r = buildRecipients(
      primaryTeacher: 't@school.org',
      globalCc: ['mom@gmail.com'],
      classCc: ['tutor@outlook.com'],
      extraCc: ['dad@yahoo.com'],
    );
    expect(r.cc, ['mom@gmail.com', 'tutor@outlook.com', 'dad@yahoo.com']);
  });

  test('duplicates are removed regardless of capitalization', () {
    final r = buildRecipients(
      primaryTeacher: 't@school.org',
      globalCc: ['Mom@Gmail.com'],
      classCc: ['mom@gmail.com', 'dad@x.com'],
      extraCc: ['DAD@X.COM'],
    );
    expect(r.cc, ['Mom@Gmail.com', 'dad@x.com']);
  });

  test('additional teachers are in To and removed from CC', () {
    final r = buildRecipients(
      primaryTeacher: 't@school.org',
      additionalTo: ['coteacher@school.org', 'T@school.org'],
      classCc: ['coteacher@school.org', 'mom@gmail.com'],
    );
    expect(r.to, ['t@school.org', 'coteacher@school.org']);
    expect(r.cc, ['mom@gmail.com']);
  });

  test('recipient domains do not need to match each other', () {
    final r = buildRecipients(
      primaryTeacher: 'teacher@district.k12.ca.us',
      globalCc: ['parent@icloud.com', 'other@protonmail.com'],
    );
    expect(r.to, hasLength(1));
    expect(r.cc, hasLength(2));
  });
}
