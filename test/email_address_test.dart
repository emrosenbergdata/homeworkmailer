import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/domain/email_address.dart';

void main() {
  group('EmailAddress.validate', () {
    for (final valid in [
      'teacher@school.org',
      'First.Last+hw@sub.district.k12.us',
      "o'brien@example.ie",
      '  padded@example.com  ',
      'a@b.co',
    ]) {
      test('accepts "$valid"', () {
        expect(EmailAddress.validate(valid), isNull);
      });
    }

    for (final invalid in [
      '',
      '   ',
      'no-at-sign',
      '@example.com',
      'name@',
      'a@@example.com',
      'a@b@example.com',
      'two words@example.com',
      '.lead@example.com',
      'trail.@example.com',
      'dou..ble@example.com',
      'name@localhost',
      'name@-bad.com',
      'name@bad-.com',
      'name@example.c',
      'name@example.123',
      'name@exa_mple.com',
    ]) {
      test('rejects "$invalid"', () {
        expect(EmailAddress.validate(invalid), isNotNull);
      });
    }

    test('rejects overly long addresses', () {
      expect(EmailAddress.validate('${'a' * 65}@example.com'), isNotNull);
      expect(EmailAddress.validate('a@${'b' * 250}.com'), isNotNull);
    });
  });

  test('normalize ignores case and surrounding spaces', () {
    expect(EmailAddress.normalize('  Mom@Example.COM '), 'mom@example.com');
  });

  test(
    'dedupe removes blanks and case-insensitive repeats, keeps first form',
    () {
      expect(
        EmailAddress.dedupe(['Mom@x.com', '', 'dad@x.com', 'mom@X.com ']),
        ['Mom@x.com', 'dad@x.com'],
      );
    },
  );
}
