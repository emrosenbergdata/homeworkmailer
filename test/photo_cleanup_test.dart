import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/data/app_database.dart';
import 'package:homeworkmailer/data/image_store.dart';
import 'package:homeworkmailer/data/models.dart';
import 'package:homeworkmailer/data/photo_cleanup.dart';
import 'package:homeworkmailer/data/repositories.dart';
import 'package:homeworkmailer/data/submission_models.dart';
import 'package:homeworkmailer/data/submission_repository.dart';
import 'package:homeworkmailer/domain/photo_keeping.dart';
import 'package:homeworkmailer/services/storage_space.dart';
import 'package:homeworkmailer/ui/settings/photo_storage_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  group('keeping choices', () {
    test('90 days is the default, and unknown values fall back to it', () {
      expect(PhotoKeeping.parse(null), PhotoKeeping.days90);
      expect(PhotoKeeping.parse('nonsense'), PhotoKeeping.days90);
      expect(PhotoKeeping.parse('year1'), PhotoKeeping.year1);
    });

    test('forever never deletes', () {
      expect(PhotoKeeping.forever.cutoff(DateTime(2026)), isNull);
      expect(PhotoKeeping.forever.deleteAfter(DateTime(2026)), isNull);
    });

    test('dates', () {
      final sent = DateTime.utc(2026, 1, 1);
      expect(PhotoKeeping.days30.deleteAfter(sent), DateTime.utc(2026, 1, 31));
      expect(
        PhotoKeeping.days90.cutoff(DateTime.utc(2026, 4, 1)),
        DateTime.utc(2026, 1, 1),
      );
    });
  });

  test('space is low at 20% free or less', () {
    expect(const StorageSpace(free: 20, total: 100).isLow, isTrue);
    expect(const StorageSpace(free: 21, total: 100).isLow, isFalse);
    expect(const StorageSpace(free: 0, total: 0).isLow, isFalse);
  });

  test('sizes', () {
    expect(formatBytes(0), '0 MB');
    expect(formatBytes(3565158), '3.4 MB');
    expect(formatBytes(52428800), '50 MB');
    expect(formatBytes(1288490189), '1.2 GB');
  });

  group('cleaning up', () {
    late AppDatabase database;
    late SubmissionRepository repo;
    late Directory temp;
    late ImageStore images;
    late PhotoCleanup cleanup;
    late int classId;

    setUpAll(sqfliteFfiInit);

    setUp(() async {
      database = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      repo = SubmissionRepository(database.db);
      temp = await Directory.systemTemp.createTemp('hm_keep');
      images = ImageStore(Directory('${temp.path}/assignments'));
      cleanup = PhotoCleanup(repo, images);
      classId = await ClassRepository(
        database.db,
      ).save(const SchoolClass(subjectName: 'Math', teacherEmail: 't@s.org'));
    });

    tearDown(() async {
      await database.close();
      await temp.delete(recursive: true);
    });

    /// An assignment with one photo, in [status], last sent [daysAgo] days
    /// ago (if sent).
    Future<int> assignment(
      SubmissionStatus status, {
      int daysAgo = 0,
      int? resentDaysAgo,
    }) async {
      final id = await repo.create(
        classId: classId,
        className: 'Math',
        assignmentName: 'Worksheet',
        expectedPages: 1,
      );
      final photo = File('${temp.path}/p$id.jpg')..writeAsStringSync('page');
      final relative = await images.importCapture(id, photo.path);
      await repo.addPage(id, relative, null);
      final when = DateTime.now()
          .toUtc()
          .subtract(Duration(days: daysAgo))
          .toIso8601String();
      switch (status) {
        case SubmissionStatus.sent:
          await repo.markSent(id, providerMessageId: 'm$id');
          await database.db.update(
            'submissions',
            {'sent_at': when},
            where: 'id = ?',
            whereArgs: [id],
          );
          await database.db.update(
            'send_log',
            {'sent_at': when},
            where: 'submission_id = ?',
            whereArgs: [id],
          );
          if (resentDaysAgo != null) {
            await repo.recordResend(
              id,
              providerMessageId: 'r$id',
              to: const ['t@s.org'],
              cc: const [],
            );
            await database.db.update(
              'send_log',
              {
                'sent_at': DateTime.now()
                    .toUtc()
                    .subtract(Duration(days: resentDaysAgo))
                    .toIso8601String(),
              },
              where: 'submission_id = ? AND is_resend = 1',
              whereArgs: [id],
            );
          }
        case SubmissionStatus.failed:
          await repo.markFailed(id, 'offline');
        case SubmissionStatus.needsAttention:
          await repo.markNeedsAttention(id, 'ambiguous');
        default:
          break;
      }
      return id;
    }

    bool hasFiles(int id) => Directory(images.absolute('$id')).existsSync();

    test('only sent assignments past the time lose their photos', () async {
      final old = await assignment(SubmissionStatus.sent, daysAgo: 100);
      final recent = await assignment(SubmissionStatus.sent, daysAgo: 10);
      final failed = await assignment(SubmissionStatus.failed);
      final unsure = await assignment(SubmissionStatus.needsAttention);
      final draft = await assignment(SubmissionStatus.draft);
      // Make the unsent ones look old too: they must still be kept.
      await database.db.update(
        'submissions',
        {
          'created_at': '2020-01-01T00:00:00.000Z',
          'updated_at': '2020-01-01T00:00:00.000Z',
        },
        where: 'status != ?',
        whereArgs: ['sent'],
      );

      expect(await cleanup.run(PhotoKeeping.days90), 1);

      expect(hasFiles(old), isFalse);
      for (final id in [recent, failed, unsure, draft]) {
        expect(hasFiles(id), isTrue, reason: 'assignment $id');
      }
      final cleaned = (await repo.get(old))!;
      expect(cleaned.photosDeletedAt, isNotNull);
      expect(cleaned.hasPhotos, isFalse);
      expect(cleaned.status, SubmissionStatus.sent);
      // The history is kept.
      expect(await repo.sendLog(old), hasLength(1));
      expect(await repo.pages(old), hasLength(1));

      // Running again changes nothing.
      expect(await cleanup.run(PhotoKeeping.days90), 0);
    });

    test('sending again starts the time over', () async {
      final id = await assignment(
        SubmissionStatus.sent,
        daysAgo: 100,
        resentDaysAgo: 5,
      );
      expect(await cleanup.run(PhotoKeeping.days30), 0);
      expect(hasFiles(id), isTrue);
      expect(
        (await repo.get(id))!.lastSentAt!
            .isAfter(DateTime.now().subtract(const Duration(days: 6))),
        isTrue,
      );
    });

    test('forever keeps everything', () async {
      final id = await assignment(SubmissionStatus.sent, daysAgo: 1000);
      expect(await cleanup.run(PhotoKeeping.forever), 0);
      expect(hasFiles(id), isTrue);
    });

    test('photos are not deleted while being sent again', () async {
      final id = await assignment(SubmissionStatus.sent, daysAgo: 100);
      expect(await repo.beginResend(id), isTrue);
      expect(await cleanup.run(PhotoKeeping.days30), 0);
      expect(await cleanup.deletePhotos(id), isFalse);
      expect(hasFiles(id), isTrue);
      await repo.endResend(id);
      expect(await cleanup.deletePhotos(id), isTrue);
      expect(hasFiles(id), isFalse);
    });

    test('deleting by hand only works for sent assignments', () async {
      final failed = await assignment(SubmissionStatus.failed);
      expect(await cleanup.deletePhotos(failed), isFalse);
      expect(hasFiles(failed), isTrue);
    });

    test('delete all sent keeps unsent photos', () async {
      final a = await assignment(SubmissionStatus.sent, daysAgo: 1);
      final b = await assignment(SubmissionStatus.sent);
      final failed = await assignment(SubmissionStatus.failed);
      expect(await cleanup.deleteAllSent(), 2);
      expect(hasFiles(a), isFalse);
      expect(hasFiles(b), isFalse);
      expect(hasFiles(failed), isTrue);
    });

    test('space used', () async {
      expect(await images.usedBytes(), 0);
      await assignment(SubmissionStatus.draft);
      expect(await images.usedBytes(), 4);
      final id = await assignment(SubmissionStatus.draft);
      expect(await images.usedBytes(), 8);
      expect(await images.submissionBytes(id), 4);
      expect(await images.submissionBytes(999), 0);
    });
  });
}
