import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/data/app_database.dart';
import 'package:homeworkmailer/data/image_store.dart';
import 'package:homeworkmailer/data/models.dart';
import 'package:homeworkmailer/data/repositories.dart';
import 'package:homeworkmailer/data/submission_repository.dart';
import 'package:homeworkmailer/imaging/page_analyzer.dart';
import 'package:homeworkmailer/imaging/quality.dart';
import 'package:homeworkmailer/services/services.dart';
import 'package:homeworkmailer/services/speech.dart';
import 'package:homeworkmailer/state/assignment_session.dart';
import 'package:path/path.dart' as p;

import 'support/fakes.dart';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Fake analysis: the "photo" file's text decides the result, e.g. "A" and
/// "A" are duplicates, "B" is different, "blurry" fails, "broken" throws.
Future<PageAnalysis> fakeAnalyze(String path) async {
  final content = await File(path).readAsString();
  if (content == 'broken') throw const FormatException('bad image');
  final seed = content.codeUnits.fold<int>(0, (a, b) => a * 31 + b) & 0xff;
  // Random points: the same content gives identical points (a match),
  // different content gives unrelated ones.
  final random = Random(seed);
  const count = 60;
  return PageAnalysis(
    width: 100,
    height: 100,
    metrics: const QualityMetrics(
      blurScore: 100,
      brightness: 150,
      contrast: 40,
    ),
    issues: content == 'blurry'
        ? const [QualityIssue(QualityIssueKind.blurry, IssueSeverity.fail)]
        : const [],
    features: PageFeatures(
      width: 800,
      height: 800,
      xs: Float32List.fromList([
        for (var i = 0; i < count; i++) random.nextDouble() * 800,
      ]),
      ys: Float32List.fromList([
        for (var i = 0; i < count; i++) random.nextDouble() * 800,
      ]),
      descriptors: Uint32List.fromList([
        for (var i = 0; i < count * 8; i++) random.nextInt(1 << 32),
      ]),
    ),
  );
}

void main() {
  late AppDatabase database;
  late Directory temp;
  late ImageStore images;
  late SubmissionRepository repo;
  late int submissionId;
  var photoCounter = 0;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    temp = await Directory.systemTemp.createTemp('hm_test');
    images = ImageStore(Directory('${temp.path}/assignments'));
    repo = SubmissionRepository(database.db);
    final classId = await ClassRepository(database.db).save(
      const SchoolClass(subjectName: 'Chemistry', teacherEmail: 't@s.org'),
    );
    submissionId = await repo.create(
      classId: classId,
      className: 'Chemistry',
      assignmentName: 'Lab 3',
      expectedPages: 3,
    );
  });

  tearDown(() async {
    await database.close();
    await temp.delete(recursive: true);
  });

  Future<AssignmentSession> openSession() => AssignmentSession.open(
    submissionId,
    repository: repo,
    services: Services(
      images: images,
      speaker: RecordingSpeaker(),
      analyze: fakeAnalyze,
      email: FakeEmailProvider(),
    ),
  );

  /// Writes a fake camera photo containing [content].
  Future<String> photo(String content) async {
    final file = File('${temp.path}/camera_${photoCounter++}.jpg');
    await file.writeAsString(content);
    return file.path;
  }

  test('photos are stored privately and numbered in order', () async {
    final session = await openSession();
    await session.addCapture(await photo('A'));
    await session.addCapture(await photo('B'));

    expect(session.pages.map((p) => p.pageNumber), [1, 2]);
    final stored = File(session.imagePath(session.pages.first));
    expect(stored.existsSync(), isTrue);
    expect(p.isWithin(images.root.path, stored.path), isTrue);
  });

  test('a repeated page is flagged and can be kept on purpose', () async {
    final session = await openSession();
    await session.addCapture(await photo('A'));
    await session.addCapture(await photo('B'));
    final result = await session.addCapture(await photo('A'));

    expect(result.newDuplicates, hasLength(1));
    expect(
      result.newDuplicates.single.message,
      'Pages 1 and 3 may be duplicates.',
    );

    await session.keepBoth(result.newDuplicates.single);
    expect(session.unresolvedDuplicates, isEmpty);

    // Confirmation survives reopening the assignment.
    final reopened = await openSession();
    expect(reopened.unresolvedDuplicates, isEmpty);
  });

  test('retaking a duplicate resolves it and deletes the old photo', () async {
    final session = await openSession();
    await session.addCapture(await photo('A'));
    await session.addCapture(await photo('A'));
    final oldPath = session.imagePath(session.pages[1]);

    final result = await session.replacePage(
      session.pages[1],
      await photo('C'),
    );
    expect(result.newDuplicates, isEmpty);
    expect(result.page.pageNumber, 2);
    expect(File(oldPath).existsSync(), isFalse);
  });

  test('the expected page count can be corrected', () async {
    final session = await openSession();
    for (final c in ['A', 'B', 'C', 'D']) {
      await session.addCapture(await photo(c));
    }
    expect(session.expectedPages, 3);

    await session.setExpectedPages(4);
    expect(session.expectedPages, 4);
    expect((await openSession()).expectedPages, 4);
    expect(() => session.setExpectedPages(0), throwsArgumentError);
  });

  test('delete renumbers pages; move changes order', () async {
    final session = await openSession();
    for (final c in ['A', 'B', 'C']) {
      await session.addCapture(await photo(c));
    }
    final ids = session.pages.map((p) => p.id).toList();

    await session.movePage(2, 0);
    expect(session.pages.map((p) => p.id), [ids[2], ids[0], ids[1]]);

    await session.deletePage(session.pages[1]);
    expect(session.pages.map((p) => p.id), [ids[2], ids[1]]);
    expect(session.pages.map((p) => p.pageNumber), [1, 2]);
  });

  test('failed quality is recorded; unreadable photos are kept', () async {
    final session = await openSession();
    final blurry = await session.addCapture(await photo('blurry'));
    expect(blurry.page.hasFailedQuality, isTrue);

    final broken = await session.addCapture(await photo('broken'));
    expect(broken.page.features, isNull);
    expect(broken.page.issues.single.kind, QualityIssueKind.notChecked);
    expect(File(session.imagePath(broken.page)).existsSync(), isTrue);
  });

  test('discard deletes the assignment and its photos', () async {
    final session = await openSession();
    await session.addCapture(await photo('A'));
    await session.discard();
    expect(await repo.get(submissionId), isNull);
    expect(
      Directory('${images.root.path}/$submissionId').existsSync(),
      isFalse,
    );
  });

  test('image paths cannot escape the private folder', () {
    expect(() => images.absolute('../outside.jpg'), throwsArgumentError);
  });

  test('deleting the class keeps the unsent assignment', () async {
    final classes = ClassRepository(database.db);
    final classId = (await classes.list()).single.id!;
    await classes.delete(classId);
    final s = (await repo.get(submissionId))!;
    expect(s.classId, isNull);
    expect(s.className, 'Chemistry');
  });
}
