/// Subject, body and attachment names (spec §7.1).
library;

/// '[Class] – [Assignment Name] – [Student Name]'.
String emailSubject({
  required String className,
  required String assignmentName,
  required String studentName,
}) => '${className.trim()} – ${assignmentName.trim()} – ${studentName.trim()}';

/// [firstSentOn] is set when resending an assignment the teacher may have
/// lost.
String emailBody({
  required String className,
  required String assignmentName,
  required String studentName,
  DateTime? firstSentOn,
}) =>
    'Hello,\n\n'
    'Attached is my ${assignmentName.trim()} for ${className.trim()}.\n\n'
    '${firstSentOn == null ? '' : 'I’m sending this again in case the first '
              'email was missed. I first sent it on '
              '${longDate(firstSentOn)}.\n\n'}'
    'Thank you,\n'
    '${studentName.trim()}\n';

/// e.g. "December 15, 2026" (local date).
String longDate(DateTime date) {
  const months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July', //
    'August', 'September', 'October', 'November', 'December',
  ];
  final d = date.toLocal();
  return '${months[d.month - 1]} ${d.day}, ${d.year}';
}

/// e.g. "Chemistry_Chapter_6_Page_01.jpg". Letters and digits only, so the
/// name works in every email program.
String attachmentFilename({
  required String className,
  required String assignmentName,
  required int pageNumber,
  required int pageCount,
}) {
  String clean(String s) => s
      .trim()
      .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  final digits = pageCount < 100 ? 2 : pageCount.toString().length;
  final parts = [
    clean(className),
    clean(assignmentName),
    'Page_${pageNumber.toString().padLeft(digits, '0')}',
  ].where((p) => p.isNotEmpty);
  return '${parts.join('_')}.jpg';
}
