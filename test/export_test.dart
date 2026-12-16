import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/data/app_database.dart';
import 'package:homeworkmailer/data/image_store.dart';
import 'package:homeworkmailer/data/models.dart';
import 'package:homeworkmailer/data/repositories.dart';
import 'package:homeworkmailer/data/submission_models.dart';
import 'package:homeworkmailer/data/submission_repository.dart';
import 'package:homeworkmailer/export/history_export.dart';
import 'package:homeworkmailer/export/photo_export.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Submission submission({
  int id = 1,
  String className = 'Math',
  String assignmentName = 'Worksheet 3',
  SubmissionStatus status = SubmissionStatus.sent,
  DateTime? sentAt,
  DateTime? createdAt,
  String? lastError,
  String? providerMessageId = 'msg-123',
  List<String> to = const ['teacher@school.org'],
  List<String> cc = const [],
  int pageCount = 2,
  int resendCount = 0,
}) => Submission(
  id: id,
  classId: 1,
  className: className,
  assignmentName: assignmentName,
  expectedPages: 2,
  status: status,
  extraCc: const [],
  removedCc: const [],
  confirmedDuplicates: const {},
  createdAt: createdAt ?? DateTime(2026, 12, 1, 9),
  sentAt: sentAt,
  lastError: lastError,
  providerMessageId: providerMessageId,
  senderEmail: 'sam@gmail.com',
  toRecipients: to,
  ccRecipients: cc,
  pageCount: pageCount,
  sendAttempts: 1,
  resendCount: resendCount,
);

void main() {
  group('CSV cells', () {
    test('plain text is left alone', () {
      expect(csvCell('Math'), 'Math');
    });

    test('commas, quotes and line breaks are quoted', () {
      expect(csvCell('a, b'), '"a, b"');
      expect(csvCell('say "hi"'), '"say ""hi"""');
      expect(csvCell('two\nlines'), '"two\nlines"');
    });

    test('text a spreadsheet would run as a formula is made harmless', () {
      expect(csvCell('=HYPERLINK("x")'), '"\'=HYPERLINK(""x"")"');
      expect(csvCell('+1'), "'+1");
      expect(csvCell('-'), "'-");
      expect(csvCell('@x'), "'@x");
    });
  });

  group('history CSV', () {
    test('has the spec columns, one row per assignment', () {
      final csv = historyCsv([
        submission(
          sentAt: DateTime(2026, 12, 15, 14, 5),
          cc: ['mom@example.com', 'dad@example.com'],
          resendCount: 1,
        ),
        submission(
          id: 2,
          assignmentName: 'Essay, draft 2',
          status: SubmissionStatus.failed,
          lastError: 'offline',
          providerMessageId: null,
        ),
      ]);
      expect(csv.startsWith('﻿'), isTrue);
      final lines = csv.substring(1).trimRight().split('\r\n');
      expect(lines, hasLength(3));
      expect(lines[0], historyCsvColumns.join(','));
      expect(
        lines[1],
        '2026-12-15 14:05,Math,Worksheet 3,sam@gmail.com,teacher@school.org,'
        'mom@example.com; dad@example.com,2,2,Sent (accepted by Gmail),'
        'msg-123,1,1,',
      );
      expect(lines[2], contains('"Essay, draft 2"'));
      expect(lines[2], contains('Not sent'));
      expect(lines[2], endsWith('No internet connection'));
    });

    test('an old error is not shown once the assignment was sent', () {
      final csv = historyCsv([
        submission(sentAt: DateTime(2026, 12, 15), lastError: 'offline'),
      ]);
      expect(csv, isNot(contains('No internet')));
    });

    test('marked-as-sent assignments say so', () {
      expect(
        statusLabel(submission(providerMessageId: null)),
        'Marked as sent by the student',
      );
    });
  });

  group('filtering', () {
    final early = submission(id: 1, sentAt: DateTime(2026, 11, 2, 8));
    final late = submission(id: 2, sentAt: DateTime(2026, 12, 15, 23, 59));
    final unsent = submission(
      id: 3,
      status: SubmissionStatus.failed,
      createdAt: DateTime(2026, 12, 10),
    );

    test('newest first, everything by default', () {
      expect(
        filterHistory([
          early,
          unsent,
          late,
        ], const HistoryFilter()).map((s) => s.id),
        [2, 3, 1],
      );
    });

    test('date range includes the whole last day', () {
      final rows = filterHistory(
        [early, unsent, late],
        HistoryFilter(from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 15)),
      );
      expect(rows.map((s) => s.id), [2, 3]);
    });

    test('sent only', () {
      final rows = filterHistory([
        early,
        unsent,
        late,
      ], const HistoryFilter(sentOnly: true));
      expect(rows.map((s) => s.id), [2, 1]);
    });
  });

  group('history PDF', () {
    test('makes a PDF, even with letters the font lacks', () async {
      final bytes = await historyPdf(
        [
          submission(
            sentAt: DateTime(2026, 12, 15),
            assignmentName: 'Math – 数学',
          ),
        ],
        filter: const HistoryFilter(),
        createdAt: DateTime(2026, 12, 16),
        studentName: 'Zoë Lee',
      );
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
    });

    test('an empty list still makes a PDF', () async {
      final bytes = await historyPdf(
        const [],
        filter: HistoryFilter(sentOnly: true, from: DateTime(2026)),
        createdAt: DateTime(2026, 12, 16),
      );
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
    });

    test('text is limited to what the PDF font can show', () {
      expect(pdfText('Math – “quiz” Zoë 数'), 'Math - "quiz" Zoë ?');
    });
  });

  group('photo ZIP', () {
    late Directory temp;
    late ImageStore images;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('hm_zip');
      images = ImageStore(Directory('${temp.path}/assignments'));
    });

    tearDown(() => temp.delete(recursive: true));

    SubmissionPage page(int number, String original, {String? processed}) =>
        SubmissionPage(
          id: number,
          submissionId: 1,
          pageNumber: number,
          originalPath: original,
          processedPath: processed,
          issues: const [],
          qualityAcknowledged: false,
        );

    Future<void> photo(String relative, String content) async {
      final file = File(images.absolute(relative));
      await file.parent.create(recursive: true);
      await file.writeAsString(content);
    }

    test('pages in order with a manifest; missing photos are listed', () async {
      await photo('1/a.jpg', 'first photo');
      await photo('1/a_edit.jpg', 'first cropped');
      await photo('1/b.jpg', 'second photo');
      await photo('2/c.jpg', 'other');

      final zipPath = '${temp.path}/out.zip';
      final result = await writePhotoZip(
        [
          PhotoExportItem(
            submission(
              sentAt: DateTime(2026, 12, 15),
              className: 'Math/Science',
            ),
            [
              page(1, '1/a.jpg', processed: '1/a_edit.jpg'),
              page(2, '1/b.jpg'),
              page(3, '1/gone.jpg'),
            ],
          ),
          PhotoExportItem(
            submission(
              id: 2,
              sentAt: DateTime(2026, 12, 15),
              className: 'Math/Science',
            ),
            [page(1, '2/c.jpg')],
          ),
        ],
        zipPath,
        images.absolute,
      );
      expect(result.photos, 3);
      expect(result.missing, 1);

      final archive = ZipDecoder().decodeBytes(
        await File(zipPath).readAsBytes(),
      );
      String read(String name) =>
          utf8.decode(archive.findFile(name)!.content as List<int>);

      const folder = '2026-12-15 Math_Science - Worksheet 3';
      expect(read('$folder/page_01.jpg'), 'first cropped');
      expect(read('$folder/page_02.jpg'), 'second photo');
      expect(archive.findFile('$folder/page_03.jpg'), isNull);
      expect(read('$folder (2)/page_01.jpg'), 'other');

      // Starts with a byte-order mark so Excel reads accents correctly
      // (utf8.decode drops it).
      final raw = archive.findFile('manifest.csv')!.content as List<int>;
      expect(raw.take(3), [0xEF, 0xBB, 0xBF]);
      final manifest = read('manifest.csv').trimRight();
      final lines = manifest.split('\r\n');
      expect(lines.first, photoManifestColumns.join(','));
      expect(
        lines[1],
        contains('$folder/page_01.jpg,a.jpg,Cropped and straightened'),
      );
      expect(lines[2], contains('page_02.jpg,b.jpg,Photo as taken'));
      expect(lines[3], contains('Missing - no longer on this phone,gone.jpg'));

      // The photos on the phone are untouched.
      expect(
        await File(images.absolute('1/a.jpg')).readAsString(),
        'first photo',
      );
    });

    test('safe file names', () {
      expect(safeFileName('Math: Unit 3 / Test?'), 'Math_ Unit 3 _ Test_');
      expect(safeFileName('../secret'), '_secret');
      expect(safeFileName('   '), 'assignment');
      expect(safeFileName('a' * 100), hasLength(80));
    });
  });

  group('listing everything', () {
    setUpAll(sqfliteFfiInit);

    test('every status, newest first', () async {
      final database = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(database.close);
      final repo = SubmissionRepository(database.db);
      final classId = await ClassRepository(
        database.db,
      ).save(const SchoolClass(subjectName: 'Math', teacherEmail: 't@s.org'));
      Future<int> create(String name) => repo.create(
        classId: classId,
        className: 'Math',
        assignmentName: name,
        expectedPages: 1,
      );
      final first = await create('First');
      await repo.markFailed(first, 'offline');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final second = await create('Second');
      await repo.markSent(second, providerMessageId: 'abc');

      final all = await repo.listAll();
      expect(all.map((s) => s.assignmentName), ['Second', 'First']);
      expect(all.last.status, SubmissionStatus.failed);
    });
  });
}
