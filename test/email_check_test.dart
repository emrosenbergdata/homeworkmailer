import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/domain/email_typos.dart';
import 'package:homeworkmailer/services/mail_domain.dart';

/// A DNS answer to "MX for example.org" with [rcode] and MX records whose
/// server names are given ('' = the "no email" marker).
Uint8List dnsAnswer({int rcode = 0, List<String> servers = const []}) {
  final bytes = <int>[
    0x12, 0x34, // id
    0x81, 0x80 | rcode, // flags
    0, 1, // one question
    0, servers.length, // answers
    0, 0, 0, 0,
  ];
  List<int> name(String n) => [
    for (final label in n.split('.').where((l) => l.isNotEmpty)) ...[
      label.length,
      ...label.codeUnits,
    ],
    0,
  ];
  bytes
    ..addAll(name('example.org'))
    ..addAll([0, 15, 0, 1]);
  for (final server in servers) {
    final rdata = [0, 10, ...name(server)];
    bytes
      ..addAll([0xC0, 12]) // pointer to the question's name
      ..addAll([0, 15, 0, 1, 0, 0, 1, 0])
      ..addAll([0, rdata.length])
      ..addAll(rdata);
  }
  return Uint8List.fromList(bytes);
}

void main() {
  group('typo suggestions', () {
    test('common domains', () {
      expect(suggestEmailFix('mom@gmial.com'), 'mom@gmail.com');
      expect(suggestEmailFix('mom@gmal.com'), 'mom@gmail.com');
      expect(suggestEmailFix('Dad@Hotmial.com'), 'Dad@hotmail.com');
      expect(suggestEmailFix('a@yaho.com'), 'a@yahoo.com');
    });

    test('mistyped endings', () {
      expect(suggestEmailFix('t@school.ogr'), 't@school.org');
      expect(suggestEmailFix('t@district.con'), 't@district.com');
    });

    test('correct addresses get no suggestion', () {
      expect(suggestEmailFix('mom@gmail.com'), isNull);
      expect(suggestEmailFix('t@lincoln.k12.ca.us'), isNull);
      expect(suggestEmailFix('t@school.org'), isNull);
      expect(suggestEmailFix('not an address'), isNull);
    });
  });

  group('reading DNS answers', () {
    test('mail servers', () {
      expect(
        readMxAnswer(dnsAnswer(servers: ['mx1.example.org'])),
        MxAnswer.mailServers,
      );
    });

    test('a domain that does not exist', () {
      expect(readMxAnswer(dnsAnswer(rcode: 3)), MxAnswer.noDomain);
    });

    test('the "takes no email" marker', () {
      expect(readMxAnswer(dnsAnswer(servers: [''])), MxAnswer.noMailMarker);
    });

    test('exists but lists no mail servers', () {
      expect(readMxAnswer(dnsAnswer()), MxAnswer.noneListed);
    });

    test('garbage or a server failure is not taken as "no email"', () {
      expect(readMxAnswer(Uint8List(5)), MxAnswer.unreadable);
      expect(readMxAnswer(dnsAnswer(rcode: 2)), MxAnswer.unreadable);
      final cut = dnsAnswer(servers: ['mx1.example.org']);
      expect(
        readMxAnswer(Uint8List.sublistView(cut, 0, cut.length - 8)),
        MxAnswer.unreadable,
      );
    });
  });
}
