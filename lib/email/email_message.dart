import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// A file attached to an email.
class EmailAttachment {
  const EmailAttachment({
    required this.filename,
    required this.bytes,
    this.mimeType = 'image/jpeg',
  });

  final String filename;
  final Uint8List bytes;
  final String mimeType;
}

/// An email ready to be sent, independent of the provider.
class OutgoingEmail {
  const OutgoingEmail({
    required this.from,
    required this.to,
    required this.cc,
    required this.subject,
    required this.body,
    required this.attachments,
    required this.messageId,
    required this.date,
    this.fromName,
  });

  final String from;
  final String? fromName;
  final List<String> to;
  final List<String> cc;
  final String subject;
  final String body;

  /// In page order.
  final List<EmailAttachment> attachments;

  /// Unique id for this message (RFC 5322 Message-ID, without <>), so the
  /// same submission can be recognised in the Sent folder.
  final String messageId;
  final DateTime date;

  int get attachmentBytes =>
      attachments.fold(0, (sum, a) => sum + a.bytes.length);

  /// The message as a standard MIME email (RFC 5322 / 2045), the format
  /// Gmail's send API accepts.
  Uint8List toMime({String? boundary}) {
    final b = boundary ?? _randomBoundary();
    final out = StringBuffer();
    void line([String text = '']) => out.write('$text\r\n');

    line('From: ${_address(from, fromName)}');
    line('To: ${to.join(', ')}');
    if (cc.isNotEmpty) line('Cc: ${cc.join(', ')}');
    line('Subject: ${_encodeHeader(subject)}');
    line('Date: ${_rfc5322Date(date)}');
    line('Message-ID: <$messageId>');
    line('MIME-Version: 1.0');
    line('Content-Type: multipart/mixed; boundary="$b"');
    line();
    line('--$b');
    line('Content-Type: text/plain; charset=UTF-8');
    line('Content-Transfer-Encoding: base64');
    line();
    _base64Lines(utf8.encode(body), line);
    for (final a in attachments) {
      final name = _encodeHeader(a.filename);
      line('--$b');
      line('Content-Type: ${a.mimeType}; name="$name"');
      line('Content-Disposition: attachment; filename="$name"');
      line('Content-Transfer-Encoding: base64');
      line();
      _base64Lines(a.bytes, line);
    }
    line('--$b--');
    return Uint8List.fromList(utf8.encode(out.toString()));
  }

  static String _randomBoundary() {
    final random = Random.secure();
    return 'hm_${List.generate(24, (_) => random.nextInt(36).toRadixString(36)).join()}';
  }

  static String _address(String email, String? name) {
    if (name == null || name.trim().isEmpty) return email;
    return '${_encodeHeader(name.trim())} <$email>';
  }

  /// Leaves plain ASCII as is; otherwise RFC 2047 "encoded word".
  static String _encodeHeader(String text) {
    final ascii = text.codeUnits.every((c) => c >= 32 && c < 127 && c != 34);
    if (ascii) return text;
    // Encoded words may be at most 75 characters, so split into chunks of
    // whole characters, folded onto continuation lines.
    final words = <String>[];
    var chunk = StringBuffer();
    var chunkBytes = 0;
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      final size = utf8.encode(char).length;
      if (chunkBytes + size > 45) {
        words.add(chunk.toString());
        chunk = StringBuffer();
        chunkBytes = 0;
      }
      chunk.write(char);
      chunkBytes += size;
    }
    words.add(chunk.toString());
    return words
        .map((w) => '=?UTF-8?B?${base64.encode(utf8.encode(w))}?=')
        .join('\r\n ');
  }

  static void _base64Lines(List<int> bytes, void Function(String) line) {
    final encoded = base64.encode(bytes);
    for (var i = 0; i < encoded.length; i += 76) {
      line(encoded.substring(i, min(i + 76, encoded.length)));
    }
  }

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String _rfc5322Date(DateTime date) {
    final d = date.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${_days[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]} '
        '${d.year} ${two(d.hour)}:${two(d.minute)}:${two(d.second)} +0000';
  }
}
