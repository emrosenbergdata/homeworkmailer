import 'dart:io';

import 'package:flutter/services.dart';

/// Whether a domain is set up to receive email (spec §7.3). This is only a
/// first check: it can't tell whether a particular mailbox exists.
enum DomainCheck {
  /// The domain has mail servers (or an address mail can go to).
  ok,

  /// The domain doesn't exist or says it takes no email.
  noMail,

  /// Couldn't tell: offline, an older phone, or the lookup failed.
  unknown,
}

typedef MailDomainChecker = Future<DomainCheck> Function(String domain);

/// Skips the check (for tests and phones that can't do it).
Future<DomainCheck> uncheckedDomain(String domain) async => DomainCheck.unknown;

/// What a DNS answer to an MX question says.
enum MxAnswer {
  /// The domain doesn't exist.
  noDomain,

  /// It lists at least one mail server.
  mailServers,

  /// Its only entry says it takes no email (RFC 7505).
  noMailMarker,

  /// It exists but lists no mail servers.
  noneListed,

  /// Couldn't be read, or the lookup failed.
  unreadable,
}

const _channel = MethodChannel('homeworkmailer/dns');

/// Looks up the domain's mail servers with the phone's own DNS, the same
/// lookup the phone uses for websites; no other service is involved.
/// Android 10 and newer; elsewhere [DomainCheck.unknown].
Future<DomainCheck> checkMailDomain(String domain) async {
  try {
    final answer = await _channel
        .invokeMethod<Uint8List>('mx', {'domain': domain})
        .timeout(const Duration(seconds: 8));
    if (answer == null) return DomainCheck.unknown;
    switch (readMxAnswer(answer)) {
      case MxAnswer.mailServers:
        return DomainCheck.ok;
      case MxAnswer.noDomain || MxAnswer.noMailMarker:
        return DomainCheck.noMail;
      case MxAnswer.unreadable:
        return DomainCheck.unknown;
      case MxAnswer.noneListed:
        // With no mail servers listed, mail goes to the domain's own
        // address, if it has one.
        try {
          final found = await InternetAddress.lookup(domain)
              .timeout(const Duration(seconds: 8));
          return found.isEmpty ? DomainCheck.noMail : DomainCheck.ok;
        } on SocketException {
          return DomainCheck.noMail;
        }
    }
  } on Object {
    return DomainCheck.unknown;
  }
}

/// Reads a raw DNS answer to an MX question.
MxAnswer readMxAnswer(Uint8List answer) {
  if (answer.length < 12) return MxAnswer.unreadable;
  final data = ByteData.sublistView(answer);
  final rcode = data.getUint8(3) & 0x0F;
  if (rcode == 3) return MxAnswer.noDomain;
  if (rcode != 0) return MxAnswer.unreadable;
  final questions = data.getUint16(4);
  final answers = data.getUint16(6);

  int skipName(int at) {
    while (at < answer.length) {
      final length = answer[at];
      if (length == 0) return at + 1;
      if (length & 0xC0 == 0xC0) return at + 2;
      at += length + 1;
    }
    throw const FormatException('Bad DNS name');
  }

  try {
    var offset = 12;
    for (var i = 0; i < questions; i++) {
      offset = skipName(offset) + 4;
    }
    var mailServers = 0;
    var noMailMarker = false;
    for (var i = 0; i < answers; i++) {
      offset = skipName(offset);
      final type = data.getUint16(offset);
      final length = data.getUint16(offset + 8);
      final rdata = offset + 10;
      if (rdata + length > answer.length) return MxAnswer.unreadable;
      if (type == 15) {
        // Preference (2 bytes), then the server's name; "." is a single 0.
        if (length == 3 && answer[rdata + 2] == 0) {
          noMailMarker = true;
        } else {
          mailServers++;
        }
      }
      offset = rdata + length;
    }
    if (mailServers > 0) return MxAnswer.mailServers;
    if (noMailMarker) return MxAnswer.noMailMarker;
    return MxAnswer.noneListed;
  } on Object {
    return MxAnswer.unreadable;
  }
}
