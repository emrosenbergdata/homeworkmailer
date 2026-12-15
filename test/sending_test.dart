import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/data/app_database.dart';
import 'package:homeworkmailer/data/image_store.dart';
import 'package:homeworkmailer/data/models.dart';
import 'package:homeworkmailer/data/repositories.dart';
import 'package:homeworkmailer/data/submission_models.dart';
import 'package:homeworkmailer/data/submission_repository.dart';
import 'package:homeworkmailer/imaging/page_analyzer.dart';
import 'package:homeworkmailer/domain/email_composition.dart';
import 'package:homeworkmailer/domain/recipients.dart';
import 'package:homeworkmailer/email/email_message.dart';
import 'package:homeworkmailer/email/email_provider.dart';
import 'package:homeworkmailer/email/gmail_api.dart';
import 'package:homeworkmailer/email/submission_sender.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fakes.dart';

void main() {
  group('composition (spec §7.1)', () {
    test('subject and body follow the spec', () {
      expect(
        emailSubject(
          className: 'Chemistry',
          assignmentName: 'Chapter 6',
          studentName: 'Sam Lee',
        ),
        'Chemistry – Chapter 6 – Sam Lee',
      );
      final body = emailBody(
        className: 'Chemistry',
        assignmentName: 'Chapter 6',
        studentName: 'Sam Lee',
      );
      expect(body, startsWith('Hello,'));
      expect(body, contains('Attached is my Chapter 6 for Chemistry.'));
      expect(body, endsWith('Sam Lee\n'));
    });

    test('attachment names are clear and in page order', () {
      expect(
        attachmentFilename(
          className: 'Chemistry',
          assignmentName: 'Chapter 6!',
          pageNumber: 1,
          pageCount: 3,
        ),
        'Chemistry_Chapter_6_Page_01.jpg',
      );
      expect(
        attachmentFilename(
          className: 'AP Pre-Calc',
          assignmentName: 'HW 4.2',
          pageNumber: 12,
          pageCount: 120,
        ),
        'AP_Pre_Calc_HW_4_2_Page_012.jpg',
      );
    });
  });

  group('MIME message', () {
    final email = OutgoingEmail(
      from: 'sam@gmail.com',
      fromName: 'Sam Lee',
      to: const ['teacher@school.org'],
      cc: const ['mom@example.com', 'dad@example.com'],
      subject: 'Chemistry – Lab 3 – Sam Lee',
      body: 'Hello,\nAttached is my Lab 3.\n',
      attachments: [
        EmailAttachment(
          filename: 'Chemistry_Lab_3_Page_01.jpg',
          bytes: Uint8List.fromList([1, 2, 3]),
        ),
        EmailAttachment(
          filename: 'Chemistry_Lab_3_Page_02.jpg',
          bytes: Uint8List.fromList([4, 5, 6]),
        ),
      ],
      messageId: 'abc@homeworkmailer.app',
      date: DateTime.utc(2026, 12, 15, 9, 5, 7),
    );
    final mime = utf8.decode(email.toMime(boundary: 'BOUNDARY'));

    test('has the right headers', () {
      expect(mime, contains('From: Sam Lee <sam@gmail.com>\r\n'));
      expect(mime, contains('To: teacher@school.org\r\n'));
      expect(mime, contains('Cc: mom@example.com, dad@example.com\r\n'));
      expect(mime, contains('Date: Tue, 15 Dec 2026 09:05:07 +0000\r\n'));
      expect(mime, contains('Message-ID: <abc@homeworkmailer.app>\r\n'));
      expect(mime, contains('multipart/mixed; boundary="BOUNDARY"'));
    });

    test('encodes the subject (it contains dashes) so it decodes back', () {
      final subjectLines = RegExp(
        r'Subject: (.*?)\r\n(?=\S)',
        dotAll: true,
      ).firstMatch(mime)!.group(1)!;
      final decoded = RegExp(r'=\?UTF-8\?B\?([^?]*)\?=')
          .allMatches(subjectLines)
          .map((m) => utf8.decode(base64.decode(m.group(1)!)))
          .join();
      expect(decoded, 'Chemistry – Lab 3 – Sam Lee');
      for (final word in subjectLines.split('\r\n ')) {
        expect(word.length, lessThanOrEqualTo(75));
      }
    });

    test('attaches pages in order, base64 encoded', () {
      final first = mime.indexOf('filename="Chemistry_Lab_3_Page_01.jpg"');
      final second = mime.indexOf('filename="Chemistry_Lab_3_Page_02.jpg"');
      expect(first, greaterThan(0));
      expect(second, greaterThan(first));
      expect(mime, contains(base64.encode([1, 2, 3])));
      expect(mime.trimRight(), endsWith('--BOUNDARY--'));
    });
  });

  group('Gmail API answers', () {
    test('success returns the message id', () {
      expect(GmailApi.parseResponse(200, '{"id":"18c","threadId":"t"}'), '18c');
    });

    SendFailure failureFor(int status, [String body = '{}']) {
      try {
        GmailApi.parseResponse(status, body);
      } on EmailSendException catch (e) {
        return e.failure;
      }
      fail('expected an error');
    }

    test('errors map to clear failures', () {
      expect(failureFor(401), SendFailure.needsReconnect);
      expect(failureFor(403), SendFailure.needsReconnect);
      expect(
        failureFor(
          403,
          '{"error":{"errors":[{"reason":"userRateLimitExceeded"}]}}',
        ),
        SendFailure.rateLimited,
      );
      expect(failureFor(413), SendFailure.tooLarge);
      expect(failureFor(429), SendFailure.rateLimited);
      expect(failureFor(503), SendFailure.serverError);
      expect(failureFor(400), SendFailure.rejected);
    });

    test('sends the MIME message with the token', () async {
      late http.Request seen;
      final api = GmailApi(
        client: MockClient((request) async {
          seen = request;
          return http.Response('{"id":"m1"}', 200);
        }),
        isOnline: () async => true,
      );
      expect(await api.send('token123', utf8.encode('MIME')), 'm1');
      expect(seen.url, GmailApi.sendUri);
      expect(seen.headers['Authorization'], 'Bearer token123');
      expect(seen.headers['Content-Type'], startsWith('message/rfc822'));
      expect(seen.body, 'MIME');
    });

    test('no internet means certainly not sent', () async {
      final api = GmailApi(
        client: MockClient((_) async => fail('should not send')),
        isOnline: () async => false,
      );
      await expectLater(
        api.send('t', [1]),
        throwsA(
          isA<EmailSendException>().having(
            (e) => e.failure,
            'failure',
            SendFailure.offline,
          ),
        ),
      );
    });

    test('a broken connection mid-send is uncertain', () async {
      final api = GmailApi(
        client: MockClient((_) async => throw http.ClientException('reset')),
        isOnline: () async => true,
      );
      await expectLater(
        api.send('t', [1]),
        throwsA(
          isA<EmailSendException>().having(
            (e) => e.failure,
            'failure',
            SendFailure.ambiguous,
          ),
        ),
      );
    });
  });

  group('sending a submission', () {
    late AppDatabase database;
    late Directory temp;
    late ImageStore images;
    late SubmissionRepository repo;
    late FakeEmailProvider provider;
    late int submissionId;
    late int classId;
    final waits = <Duration>[];

    const account = EmailAccount(
      provider: EmailProviderType.gmail,
      email: 'sam@gmail.com',
    );
    const profile = StudentProfile(firstName: 'Sam', lastName: 'Lee');
    const recipients = EmailRecipients(
      to: ['teacher@school.org'],
      cc: ['mom@example.com'],
    );

    setUpAll(sqfliteFfiInit);

    setUp(() async {
      database = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      temp = await Directory.systemTemp.createTemp('hm_send');
      images = ImageStore(Directory('${temp.path}/assignments'));
      repo = SubmissionRepository(database.db);
      provider = FakeEmailProvider();
      waits.clear();
      classId = await ClassRepository(database.db).save(
        const SchoolClass(subjectName: 'Chemistry', teacherEmail: 't@s.org'),
      );
      submissionId = await repo.create(
        classId: classId,
        className: 'Chemistry',
        assignmentName: 'Lab 3',
        expectedPages: 2,
      );
      for (final content in ['page one', 'page two']) {
        final photo = File('${temp.path}/$content.jpg')
          ..writeAsStringSync(content);
        final relative = await images.importCapture(submissionId, photo.path);
        await repo.addPage(submissionId, relative, null);
      }
    });

    tearDown(() async {
      await database.close();
      await temp.delete(recursive: true);
    });

    SubmissionSender sender({int maxBytes = 1000000}) => SubmissionSender(
      repository: repo,
      images: images,
      provider: provider,
      maxAttachmentBytes: maxBytes,
      wait: (d) async => waits.add(d),
    );

    Future<SendResult> send({bool afterUncertainResult = false}) async =>
        sender().send(
          submission: (await repo.get(submissionId))!,
          account: account,
          profile: profile,
          recipients: recipients,
          afterUncertainResult: afterUncertainResult,
        );

    test('success records Sent, recipients and the Gmail id', () async {
      final result = await send();
      expect(result.status, SubmissionStatus.sent);
      final s = (await repo.get(submissionId))!;
      expect(s.status, SubmissionStatus.sent);
      expect(s.providerMessageId, 'gmail-id-1');
      expect(s.senderEmail, 'sam@gmail.com');
      expect(s.toRecipients, ['teacher@school.org']);
      expect(s.ccRecipients, ['mom@example.com']);
      expect(s.sentAt, isNotNull);
      expect(await repo.listSent(), hasLength(1));
      expect(await repo.listUnsent(), isEmpty);

      final mime = utf8.decode(provider.sent.single);
      expect(mime, contains(base64.encode(utf8.encode('page one'))));
      expect(mime, contains('Chemistry_Lab_3_Page_02.jpg'));
      // Photos are kept after sending (retention comes later).
      expect(Directory(images.root.path).listSync(recursive: true), isNotEmpty);
    });

    test(
      'sends the cropped copy, or the photo if the student chose it',
      () async {
        final pages = await repo.pages(submissionId);
        for (final page in pages) {
          final copy = images.newDerivedPath(page.originalPath);
          File(images.absolute(copy)).writeAsStringSync('cropped ${page.id}');
          await repo.updatePageImage(
            page,
            processedPath: copy,
            corners: PageCorners.full,
            quarterTurns: 0,
            useOriginal: page.pageNumber == 2,
          );
        }
        await send();
        final mime = utf8.decode(provider.sent.single);
        String encoded(String text) => base64.encode(utf8.encode(text));
        expect(mime, contains(encoded('cropped ${pages[0].id}')));
        expect(mime, isNot(contains(encoded('page one'))));
        expect(mime, contains(encoded('page two')));
        expect(mime, isNot(contains(encoded('cropped ${pages[1].id}'))));
      },
    );

    test('a second Submit after sending does nothing', () async {
      await send();
      final again = await send();
      expect(again.alreadyHandled, isTrue);
      expect(provider.sent, hasLength(1));
    });

    test('a send already in progress blocks another', () async {
      final started = await repo.beginSending(
        submissionId,
        senderEmail: 'sam@gmail.com',
        to: const [],
        cc: const [],
        rfcMessageId: 'x@y',
      );
      expect(started, isTrue);
      final second = await send();
      expect(second.alreadyHandled, isTrue);
      expect(provider.sent, isEmpty);
    });

    test(
      'temporary Gmail errors are retried a limited number of times',
      () async {
        provider.sendResults.addAll([
          SendFailure.serverError,
          SendFailure.serverError,
        ]);
        final result = await send();
        expect(result.status, SubmissionStatus.sent);
        expect(waits, hasLength(2));

        // Third failure in a row gives up and asks for a manual retry.
        provider.sendResults.addAll(List.filled(3, SendFailure.serverError));
        waits.clear();
        final other = await repo.create(
          classId: classId,
          className: 'Chemistry',
          assignmentName: 'Lab 4',
          expectedPages: 1,
        );
        final photo = File('${temp.path}/lab4.jpg')..writeAsStringSync('x');
        await repo.addPage(
          other,
          await images.importCapture(other, photo.path),
          null,
        );
        final r = await sender().send(
          submission: (await repo.get(other))!,
          account: account,
          profile: profile,
          recipients: recipients,
        );
        expect(r.status, SubmissionStatus.failed);
        expect(waits, hasLength(2));
      },
    );

    test('no internet fails right away and can be retried', () async {
      provider.sendResults.add(SendFailure.offline);
      final result = await send();
      expect(result.status, SubmissionStatus.failed);
      expect(waits, isEmpty);
      final failed = (await repo.get(submissionId))!;
      expect(failed.lastError, 'offline');
      expect(await repo.listUnsent(), hasLength(1));

      final retry = await send();
      expect(retry.status, SubmissionStatus.sent);
      expect((await repo.get(submissionId))!.sendAttempts, 2);
    });

    test('an uncertain result is never resent without asking', () async {
      provider.sendResults.add(SendFailure.ambiguous);
      final result = await send();
      expect(result.status, SubmissionStatus.needsAttention);

      // A normal Submit doesn't resend...
      final again = await send();
      expect(again.alreadyHandled, isTrue);
      expect(provider.sent, isEmpty);

      // ...only an explicit "Send again" does.
      final resend = await send(afterUncertainResult: true);
      expect(resend.status, SubmissionStatus.sent);
      expect(provider.sent, hasLength(1));
    });

    test('a send interrupted by the app closing needs attention', () async {
      await repo.beginSending(
        submissionId,
        senderEmail: 'sam@gmail.com',
        to: const [],
        cc: const [],
        rfcMessageId: 'x@y',
      );
      await repo.recoverInterruptedSends();
      final s = (await repo.get(submissionId))!;
      expect(s.status, SubmissionStatus.needsAttention);
      expect(s.lastError, 'interrupted');
    });

    test('photos too large for Gmail are not sent', () async {
      final result = await sender(maxBytes: 10).send(
        submission: (await repo.get(submissionId))!,
        account: account,
        profile: profile,
        recipients: recipients,
      );
      expect(result.failure, SendFailure.tooLarge);
      expect(provider.sent, isEmpty);
    });

    group('send again (teacher lost it)', () {
      Future<SendResult> resend() async {
        final s = (await repo.get(submissionId))!;
        return sender().resend(
          submission: s,
          account: account,
          profile: profile,
          firstSentAt: DateTime(2026, 12, 15, 10),
        );
      }

      String decodedSubject(String mime) {
        final header = RegExp(
          r'Subject: (.*?)\r\n(?=\S)',
          dotAll: true,
        ).firstMatch(mime)!.group(1)!;
        return RegExp(r'=\?UTF-8\?B\?([^?]*)\?=')
            .allMatches(header)
            .map((m) => utf8.decode(base64.decode(m.group(1)!)))
            .join();
      }

      String decodedBody(String mime) {
        final part = mime.split('Content-Type: text/plain; charset=UTF-8')[1];
        final encoded = part
            .split('\r\n\r\n')[1]
            .split('--')
            .first
            .replaceAll('\r\n', '');
        return utf8.decode(base64.decode(encoded));
      }

      test('goes to the same people, marked as resent', () async {
        await send();
        final result = await resend();
        expect(result.status, SubmissionStatus.sent);
        expect(result.failure, isNull);
        expect(provider.sent, hasLength(2));

        final mime = utf8.decode(provider.sent.last);
        expect(decodedSubject(mime), 'Resent: Chemistry – Lab 3 – Sam Lee');
        expect(
          decodedBody(mime),
          contains('I first sent it on December 15, 2026.'),
        );
        expect(mime, contains('To: teacher@school.org'));
        expect(mime, contains('Cc: mom@example.com'));
        // A new message id, so it's a separate email.
        final first = utf8.decode(provider.sent.first);
        String id(String m) =>
            RegExp(r'Message-ID: <([^>]+)>').firstMatch(m)!.group(1)!;
        expect(id(mime), isNot(id(first)));

        final log = await repo.sendLog(submissionId);
        expect(log.map((r) => r.isResend), [false, true]);
        final s = (await repo.get(submissionId))!;
        expect(s.status, SubmissionStatus.sent);
        expect(s.resendCount, 1);
      });

      test('only sent assignments can be sent again', () async {
        final result = await resend();
        expect(result.alreadyHandled, isTrue);
        expect(provider.sent, isEmpty);
      });

      test('two resends at once send only one email', () async {
        await send();
        expect(await repo.beginResend(submissionId), isTrue);
        final second = await resend();
        expect(second.alreadyHandled, isTrue);
        expect(provider.sent, hasLength(1));
        await repo.endResend(submissionId);
        expect((await resend()).failure, isNull);
      });

      test('a failed resend keeps the assignment sent', () async {
        await send();
        provider.sendResults.add(SendFailure.offline);
        final result = await resend();
        expect(result.failure, SendFailure.offline);
        final s = (await repo.get(submissionId))!;
        expect(s.status, SubmissionStatus.sent);
        expect(s.resendCount, 0);
        expect(await repo.listUnsent(), isEmpty);
      });
    });

    test('lost permission asks the student to reconnect', () async {
      provider.sendResults.add(SendFailure.needsReconnect);
      final result = await send();
      expect(result.status, SubmissionStatus.failed);
      expect(result.failure, SendFailure.needsReconnect);
      expect(waits, isEmpty);
    });
  });
}
