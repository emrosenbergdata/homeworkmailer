import 'email_address.dart';

/// Final To and CC lists for one submission email.
class EmailRecipients {
  const EmailRecipients({required this.to, required this.cc});

  final List<String> to;
  final List<String> cc;
}

/// Builds the recipient lists for a submission (spec §2.4, §7.1).
///
/// - The primary teacher, plus any additional teachers, go in To.
/// - Global, class-specific and per-assignment CC addresses are combined.
/// - Duplicates are removed without regard to capitalization.
/// - An address already in To is never repeated in CC.
EmailRecipients buildRecipients({
  required String primaryTeacher,
  Iterable<String> additionalTo = const [],
  Iterable<String> globalCc = const [],
  Iterable<String> classCc = const [],
  Iterable<String> extraCc = const [],
}) {
  final to = EmailAddress.dedupe([primaryTeacher, ...additionalTo]);
  final toKeys = to.map(EmailAddress.normalize).toSet();
  final cc = EmailAddress.dedupe([...globalCc, ...classCc, ...extraCc])
      .where((email) => !toKeys.contains(EmailAddress.normalize(email)))
      .toList();
  return EmailRecipients(to: to, cc: cc);
}
