import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/submission_models.dart';

/// Shown on every history export (spec §8): the file is a record of what
/// the app did, not proof that anyone received or read an email.
const historyExportNote =
    'This is a record of what HomeworkMailer handed to Gmail. It is not '
    'proof that the teacher received or read an email.';

/// Which assignments go into a history export.
class HistoryFilter {
  const HistoryFilter({this.from, this.to, this.sentOnly = false});

  /// First day included (local calendar date), or null for no limit.
  final DateTime? from;

  /// Last day included (local calendar date), or null for no limit.
  final DateTime? to;
  final bool sentOnly;

  bool includes(Submission s) {
    if (sentOnly && s.status != SubmissionStatus.sent) return false;
    final when = historyDate(s).toLocal();
    final from = this.from;
    if (from != null &&
        when.isBefore(DateTime(from.year, from.month, from.day))) {
      return false;
    }
    final to = this.to;
    if (to != null && !when.isBefore(DateTime(to.year, to.month, to.day + 1))) {
      return false;
    }
    return true;
  }
}

/// The date an assignment is listed under: when it was sent, or else when
/// it last changed.
DateTime historyDate(Submission s) => s.sentAt ?? s.updatedAt ?? s.createdAt;

/// The assignments [filter] includes, newest first.
List<Submission> filterHistory(
  Iterable<Submission> all,
  HistoryFilter filter,
) =>
    all.where(filter.includes).toList()
      ..sort((a, b) => historyDate(b).compareTo(historyDate(a)));

/// Local date and time, e.g. "2026-12-16 15:04".
String exportDateTime(DateTime when) {
  final t = when.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:'
      '${two(t.minute)}';
}

/// Local date, e.g. "2026-12-16".
String exportDate(DateTime when) => exportDateTime(when).substring(0, 10);

String statusLabel(Submission s) => switch (s.status) {
  SubmissionStatus.draft => 'Not sent yet',
  SubmissionStatus.ready => 'Ready to send',
  SubmissionStatus.sending => 'Sending',
  SubmissionStatus.sent =>
    s.providerMessageId == null
        ? 'Marked as sent by the student'
        : 'Sent (accepted by Gmail)',
  SubmissionStatus.failed => 'Not sent',
  SubmissionStatus.needsAttention => 'Not sure it was sent',
};

/// Why the last send didn't work, in a few words; empty if it did.
String problemLabel(Submission s) {
  if (s.status == SubmissionStatus.sent) return '';
  return switch (s.lastError) {
    null => '',
    'offline' => 'No internet connection',
    'needsReconnect' => 'Gmail permission expired',
    'rejected' => 'Gmail refused the email',
    'tooLarge' => 'Photos too large to email',
    'rateLimited' => 'Too many emails sent recently',
    'serverError' => 'Gmail had a temporary problem',
    'ambiguous' || 'interrupted' => 'Connection lost while sending',
    'photoUnreadable' => 'A photo could not be read',
    _ => 'Sending did not work',
  };
}

const historyCsvColumns = [
  'Date and time',
  'Class',
  'Assignment',
  'From',
  'To',
  'CC',
  'Pages expected',
  'Pages taken',
  'Status',
  'Gmail message ID',
  'Send attempts',
  'Times sent again',
  'Problem',
];

/// A spreadsheet of [rows] (spec §8). UTF-8 with a byte-order mark so
/// Excel shows names with accents correctly. Contains no tokens.
String historyCsv(List<Submission> rows) {
  final lines = [
    historyCsvColumns.map(csvCell).join(','),
    for (final s in rows)
      [
        exportDateTime(historyDate(s)),
        s.className,
        s.assignmentName,
        s.senderEmail ?? '',
        s.toRecipients.join('; '),
        s.ccRecipients.join('; '),
        '${s.expectedPages}',
        '${s.pageCount}',
        statusLabel(s),
        s.status == SubmissionStatus.sent ? s.providerMessageId ?? '' : '',
        '${s.sendAttempts}',
        '${s.resendCount}',
        problemLabel(s),
      ].map(csvCell).join(','),
  ];
  return '﻿${lines.join('\r\n')}\r\n';
}

Uint8List historyCsvBytes(List<Submission> rows) =>
    Uint8List.fromList(utf8.encode(historyCsv(rows)));

/// One spreadsheet cell. Quotes it when needed, and stops a spreadsheet
/// from treating text that starts with = + - @ as a formula.
String csvCell(String value) {
  var text = value;
  if (text.isNotEmpty && '=+-@\t\r'.contains(text[0])) text = "'$text";
  if (text.contains(RegExp('[",\r\n]'))) {
    text = '"${text.replaceAll('"', '""')}"';
  }
  return text;
}

/// A printable report of [rows] (spec §8).
Future<Uint8List> historyPdf(
  List<Submission> rows, {
  required HistoryFilter filter,
  required DateTime createdAt,
  String? studentName,
}) {
  final doc = pw.Document(
    title: 'HomeworkMailer submission history',
    creator: 'HomeworkMailer',
  );
  final dates = switch ((filter.from, filter.to)) {
    (null, null) => 'All dates',
    (final from?, null) => 'From ${exportDate(from)}',
    (null, final to?) => 'Up to ${exportDate(to)}',
    (final from?, final to?) => '${exportDate(from)} to ${exportDate(to)}',
  };
  final small = const pw.TextStyle(fontSize: 9);

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.letter.landscape,
      margin: const pw.EdgeInsets.all(36),
      footer: (context) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Page ${context.pageNumber} of ${context.pagesCount}',
          style: small,
        ),
      ),
      build: (context) => [
        pw.Text(
          'HomeworkMailer - submission history',
          style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 6),
        if (studentName != null && studentName.trim().isNotEmpty)
          pw.Text(pdfText('Student: $studentName')),
        pw.Text('Made on ${exportDateTime(createdAt)}'),
        pw.Text(
          '$dates. ${filter.sentOnly ? 'Sent assignments only' : 'All '
                    'assignments, sent or not'}. '
          '${rows.length} ${rows.length == 1 ? 'assignment' : 'assignments'}.',
        ),
        pw.SizedBox(height: 6),
        pw.Text(historyExportNote, style: small),
        pw.SizedBox(height: 12),
        if (rows.isEmpty)
          pw.Text('No assignments match these choices.')
        else
          pw.TableHelper.fromTextArray(
            headers: [
              'Date',
              'Class and assignment',
              'Pages',
              'Status',
              'Sent to',
            ],
            data: [
              for (final s in rows)
                [
                  exportDateTime(historyDate(s)),
                  pdfText('${s.className}\n${s.assignmentName}'),
                  '${s.pageCount} of ${s.expectedPages}',
                  [
                    statusLabel(s),
                    if (problemLabel(s).isNotEmpty) problemLabel(s),
                    if (s.resendCount > 0)
                      'Sent again ${s.resendCount} '
                          '${s.resendCount == 1 ? 'time' : 'times'}',
                  ].join('\n'),
                  pdfText(
                    [
                      if (s.toRecipients.isNotEmpty)
                        'To: ${s.toRecipients.join(', ')}',
                      if (s.ccRecipients.isNotEmpty)
                        'CC: ${s.ccRecipients.join(', ')}',
                    ].join('\n'),
                  ),
                ],
            ],
            headerStyle: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
            ),
            cellStyle: small,
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
            columnWidths: const {
              0: pw.FixedColumnWidth(80),
              1: pw.FlexColumnWidth(3),
              2: pw.FixedColumnWidth(45),
              3: pw.FlexColumnWidth(2),
              4: pw.FlexColumnWidth(4),
            },
            cellAlignment: pw.Alignment.topLeft,
          ),
      ],
    ),
  );
  return doc.save();
}

/// The PDF's built-in font covers Western European letters only; other
/// characters are shown as "?" rather than breaking the report.
String pdfText(String text) {
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    buffer.write(switch (rune) {
      0x2013 || 0x2014 || 0x2212 => '-',
      0x2018 || 0x2019 => "'",
      0x201C || 0x201D => '"',
      0x2026 => '...',
      0x00D7 => 'x',
      10 => '\n',
      < 32 => ' ',
      < 127 => String.fromCharCode(rune),
      >= 160 && < 256 => String.fromCharCode(rune),
      _ => '?',
    });
  }
  return buffer.toString();
}
