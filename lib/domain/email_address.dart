/// Email address syntax checks and normalization (spec §2.3, §2.4, §7.3).
///
/// Syntax checks only prove an address is well formed. They do not prove the
/// mailbox exists.
class EmailAddress {
  EmailAddress._();

  static final RegExp _localPart = RegExp(
    r"^[A-Za-z0-9!#$%&'*+/=?^_`{|}~.-]+$",
  );
  static final RegExp _domainLabel = RegExp(
    r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$',
  );
  static final RegExp _topLevelDomain = RegExp(r'^[A-Za-z]{2,63}$');
  static final RegExp _whitespace = RegExp(r'\s');

  /// Returns `null` when [input] is a well-formed address, otherwise a short,
  /// student-friendly explanation of what is wrong.
  static String? validate(String input) {
    final value = input.trim();
    if (value.isEmpty) return 'Enter an email address.';
    if (value.length > 254) return 'This email address is too long.';
    if (_whitespace.hasMatch(value)) {
      return 'Email addresses can’t contain spaces.';
    }
    final at = value.lastIndexOf('@');
    if (at <= 0 || value.indexOf('@') != at) {
      return 'An email address needs one @, like name@school.org.';
    }
    final local = value.substring(0, at);
    final domain = value.substring(at + 1);
    if (local.length > 64 ||
        !_localPart.hasMatch(local) ||
        local.startsWith('.') ||
        local.endsWith('.') ||
        local.contains('..')) {
      return 'The part before the @ isn’t valid.';
    }
    final labels = domain.split('.');
    if (labels.length < 2 ||
        labels.any((label) => !_domainLabel.hasMatch(label)) ||
        !_topLevelDomain.hasMatch(labels.last)) {
      return 'The part after the @ should look like school.org.';
    }
    return null;
  }

  static bool isValid(String input) => validate(input) == null;

  /// Key used to compare addresses, ignoring capitalization and spaces.
  static String normalize(String input) => input.trim().toLowerCase();

  /// Removes blanks and case-insensitive duplicates, keeping the first
  /// display form of each address.
  static List<String> dedupe(Iterable<String> emails) {
    final seen = <String>{};
    final result = <String>[];
    for (final email in emails) {
      final display = email.trim();
      if (display.isEmpty) continue;
      if (seen.add(normalize(display))) result.add(display);
    }
    return result;
  }
}
