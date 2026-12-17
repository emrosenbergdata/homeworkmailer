import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/data/app_database.dart';
import 'package:homeworkmailer/data/image_store.dart';
import 'package:homeworkmailer/data/models.dart';
import 'package:homeworkmailer/data/repositories.dart';
import 'package:homeworkmailer/data/submission_models.dart';
import 'package:homeworkmailer/data/submission_repository.dart';
import 'package:homeworkmailer/domain/duplicates.dart';
import 'package:homeworkmailer/imaging/page_analyzer.dart';
import 'package:homeworkmailer/imaging/quality.dart';
import 'package:homeworkmailer/services/services.dart';
import 'package:homeworkmailer/services/speech.dart';
import 'package:homeworkmailer/state/assignment_session.dart';
import 'package:path/path.dart' as p;

import 'support/fakes.dart';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Fake analysis: the "photo" file's text decides the result, e.g. "A" and
/// "A" are duplicates, "B" is different, "blurry" fails, "broken" throws,
/// and text starting with "page" gets a cropped copy.
Future<PageAnalysis> fakeAnalyze(String path, String processedPath) async {
  final content = await File(path).readAsString();
  if (content == 'broken') throw const FormatException('bad image');
  final crops = content.startsWith('page');
  if (crops) await File(processedPath).writeAsString('cropped $content');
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
    pageFind: crops ? PageFind.found : PageFind.none,
    corners: crops ? pageOutline : null,
    processed: crops,
  );
}

final pageOutline = PageCorners(const [
  (0.1, 0.1),
  (0.9, 0.1),
  (0.9, 0.9),
  (0.1, 0.9),
]);

/// Renders by writing what was asked for into the file.
Future<void> fakeRender(
  String path,
  String outPath,
  PageCorners corners,
  int quarterTurns,
) => File(outPath).writeAsString(
  '${File(path).readAsStringSync()} turned $quarterTurns '
  '${corners.toJson()}',
);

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

  /// What the page re-checks were asked to do.
  final checks = <({String photo, String? cropped, bool cutOff})>[];

  /// Fake re-check: a "dark" file is a bit dark; a photo as taken
  /// containing "edge" may be cut off.
  Future<PageCheck> fakeCheck({
    required String photoPath,
    String? croppedPath,
    required bool checkCutOff,
  }) async {
    checks.add((photo: photoPath, cropped: croppedPath, cutOff: checkCutOff));
    final judged = await File(croppedPath ?? photoPath).readAsString();
    final photo = await File(photoPath).readAsString();
    return PageCheck(
      const QualityMetrics(blurScore: 100, brightness: 150, contrast: 40),
      [
        if (judged.contains('dark'))
          const QualityIssue(QualityIssueKind.tooDark, IssueSeverity.warning),
        if (checkCutOff && photo.contains('edge'))
          const QualityIssue(
            QualityIssueKind.touchesEdge,
            IssueSeverity.warning,
          ),
      ],
    );
  }

  Future<AssignmentSession> openSession({PageRenderer render = fakeRender}) =>
      AssignmentSession.open(
        submissionId,
        repository: repo,
        services: Services(
          images: images,
          speaker: RecordingSpeaker(),
          analyze: fakeAnalyze,
          email: FakeEmailProvider(),
          render: render,
          check: fakeCheck,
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

  group('cleaned-up pages', () {
    test('a found page is cropped; the photo as taken is kept', () async {
      final session = await openSession();
      await session.addCapture(await photo('page one'));
      final page = session.pages.single;

      expect(page.isProcessed, isTrue);
      expect(
        File(session.imagePath(page)).readAsStringSync(),
        'cropped page one',
      );
      expect(
        File(session.originalImagePath(page)).readAsStringSync(),
        'page one',
      );

      await session.setUseOriginal(page, true);
      expect(
        session.imagePath(session.pages.single),
        session.originalImagePath(page),
      );
      await session.setUseOriginal(session.pages.single, false);
      expect(session.pages.single.isProcessed, isTrue);
    });

    test('a page with no clear outline is used as taken', () async {
      final session = await openSession();
      await session.addCapture(await photo('A'));
      final page = session.pages.single;
      expect(page.isProcessed, isFalse);
      expect(page.processedPath, isNull);
      expect(session.imagePath(page), session.originalImagePath(page));
    });

    test('turning keeps the crop and replaces the previous copy', () async {
      final session = await openSession();
      await session.addCapture(await photo('page one'));
      final before = session.imagePath(session.pages.single);

      await session.rotate(session.pages.single);
      await session.rotate(session.pages.single);
      final page = session.pages.single;

      expect(page.quarterTurns, 2);
      expect(
        File(session.imagePath(page)).readAsStringSync(),
        'page one turned 2 ${pageOutline.toJson()}',
      );
      expect(File(before).existsSync(), isFalse);
      expect(File(session.originalImagePath(page)).existsSync(), isTrue);
    });

    test('turning a photo used as taken turns the whole photo', () async {
      final session = await openSession();
      await session.addCapture(await photo('A'));
      await session.rotate(session.pages.single);
      final page = session.pages.single;
      expect(
        File(session.imagePath(page)).readAsStringSync(),
        'A turned 1 ${PageCorners.full.toJson()}',
      );
    });

    test('cropping by hand saves the new outline', () async {
      final session = await openSession();
      await session.addCapture(await photo('B'));
      final corners = PageCorners(const [
        (0.2, 0.1),
        (0.8, 0.1),
        (0.9, 0.9),
        (0.1, 0.9),
      ]);
      await session.crop(session.pages.single, corners);

      final page = session.pages.single;
      expect(page.isProcessed, isTrue);
      expect(page.corners!.points, corners.points);
      // Still there after reopening.
      final reopened = await openSession();
      expect(reopened.pages.single.corners!.points, corners.points);
    });

    test('a crop by hand is checked again and clears "cut off"', () async {
      checks.clear();
      final session = await openSession();
      await session.addCapture(await photo('page edge'));
      // Start from a cut-off warning, as the camera would give.
      await repo.updatePageQuality(
        session.pages.single,
        const PageCheck(
          QualityMetrics(blurScore: 100, brightness: 150, contrast: 40),
          [QualityIssue(QualityIssueKind.touchesEdge, IssueSeverity.warning)],
        ),
      );
      await session.acknowledgeQuality(session.pages.single);

      final added = await session.crop(session.pages.single, pageOutline);
      expect(added, isEmpty);
      expect(checks.last.cutOff, isFalse);
      expect(checks.last.cropped, isNotNull);
      final page = session.pages.single;
      expect(page.croppedByHand, isTrue);
      expect(page.issues, isEmpty);

      // Back to the photo as taken: checked whole, cut-off included.
      final back = await session.setUseOriginal(page, true);
      expect(checks.last.cropped, isNull);
      expect(checks.last.cutOff, isTrue);
      expect(back.map((i) => i.kind), [QualityIssueKind.touchesEdge]);
      // A new warning means the earlier "Looks fine" no longer applies.
      expect(session.pages.single.qualityAcknowledged, isFalse);

      // And the hand crop again: still no cut-off check.
      await session.setUseOriginal(session.pages.single, false);
      expect(checks.last.cutOff, isFalse);
      expect(session.pages.single.issues, isEmpty);
    });

    test('an automatic crop keeps checking for "cut off"', () async {
      checks.clear();
      final session = await openSession();
      await session.addCapture(await photo('page'));
      await session.setUseOriginal(session.pages.single, true);
      await session.setUseOriginal(session.pages.single, false);
      expect(checks.last.cropped, isNotNull);
      expect(checks.last.cutOff, isTrue);
    });

    test('a new problem after a crop is reported', () async {
      final session = await openSession();
      await session.addCapture(await photo('dark page'));
      final added = await session.crop(session.pages.single, pageOutline);
      expect(added.map((i) => i.kind), [QualityIssueKind.tooDark]);
      expect(session.pages.single.issues.single.kind, QualityIssueKind.tooDark);
    });

    test('a failed edit leaves the page as it was', () async {
      final session = await openSession(
        render: (a, b, c, d) async {
          await File(b).writeAsString('half');
          throw const FormatException('bad image');
        },
      );
      await session.addCapture(await photo('page one'));
      final before = session.pages.single;

      await expectLater(session.rotate(before), throwsFormatException);

      final after = session.pages.single;
      expect(after.processedPath, before.processedPath);
      expect(after.quarterTurns, 0);
      // Nothing left over except the photo and its cropped copy.
      final files = images.root
          .listSync(recursive: true)
          .whereType<File>()
          .map((f) => p.basename(f.path));
      expect(files, hasLength(2));
    });

    test('deleting a page removes its cropped copy too', () async {
      final session = await openSession();
      await session.addCapture(await photo('page one'));
      final page = session.pages.single;
      final copy = session.imagePath(page);
      await session.deletePage(page);
      expect(File(copy).existsSync(), isFalse);
    });
  });

  test('a repeated page is flagged and can be kept on purpose', () async {
    final session = await openSession();
    await session.addCapture(await photo('A'));
    await session.addCapture(await photo('B'));
    final result = await session.addCapture(await photo('A'));

    expect(result.newRepeats, hasLength(1));
    expect(
      result.newRepeats.single.message,
      'Page 3 may be a repeat of page 1.',
    );
    expect(
      result.newRepeats.single.messageForEarlierPage,
      'Page 3 may be a repeat of this page.',
    );

    await session.keepPage(result.newRepeats.single);
    expect(session.repeats, isEmpty);

    // The answer survives reopening the assignment.
    final reopened = await openSession();
    expect(reopened.repeats, isEmpty);
  });

  test(
    'pages already kept stay settled when a later page matches them',
    () async {
      final session = await openSession();
      await session.addCapture(await photo('A'));
      final second = await session.addCapture(await photo('A'));
      await session.keepPage(second.newRepeats.single);

      final third = await session.addCapture(await photo('A'));
      // One warning, about page 3 only; pages 1 and 2 aren't reopened.
      expect(session.repeats, hasLength(1));
      expect(
        third.newRepeats.single.message,
        'Page 3 may be a repeat of page 1 or page 2.',
      );

      // One answer settles page 3 against both.
      await session.keepPage(third.newRepeats.single);
      expect(session.repeats, isEmpty);
    },
  );

  test('taking the page again removes the warning', () async {
    final session = await openSession();
    await session.addCapture(await photo('A'));
    await session.addCapture(await photo('A'));
    await session.deletePage(session.pages.last);
    await session.addCapture(await photo('B'));
    expect(session.repeats, isEmpty);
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
    expect(result.newRepeats, isEmpty);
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

  group('fixing the class or name', () {
    late int otherClassId;
    setUp(() async {
      otherClassId = await ClassRepository(database.db).save(
        const SchoolClass(subjectName: 'Biology', teacherEmail: 'b@s.org'),
      );
    });

    test('an unsent assignment can move class and be renamed', () async {
      final session = await openSession();
      await session.addCapture(await photo('A'));
      await session.changeClass(classId: otherClassId, className: 'Biology');
      await session.rename('  Lab 4 ');

      expect(session.submission.classId, otherClassId);
      expect(session.submission.className, 'Biology');
      expect(session.submission.assignmentName, 'Lab 4');
      expect(session.pages, hasLength(1));
      final saved = (await repo.get(submissionId))!;
      expect(saved.className, 'Biology');
      expect(saved.assignmentName, 'Lab 4');
      expect(() => session.rename('  '), throwsArgumentError);
    });

    test('a copy for another class gets its own pages and photos', () async {
      final session = await openSession();
      await session.addCapture(await photo('page one'));
      await session.addCapture(await photo('B'));
      final first = session.pages[0];
      final second = session.pages[1];
      await repo.setConfirmedDuplicates(submissionId, {
        DuplicatePair.pairKey(first.id, second.id),
      });

      final newId = await repo.copyToClass(
        submissionId,
        classId: otherClassId,
        className: 'Biology',
        pathFor: images.pathInSubmission,
      );
      final pages = await repo.pages(newId);
      await images.copyInto(newId, [
        for (final page in pages) ...[
          // The source files, by their old names.
          p.join('$submissionId', p.basename(page.originalPath)),
          if (page.processedPath != null)
            p.join('$submissionId', p.basename(page.processedPath!)),
        ],
      ]);

      final copy = (await repo.get(newId))!;
      expect(copy.status, SubmissionStatus.draft);
      expect(copy.classId, otherClassId);
      expect(copy.className, 'Biology');
      expect(copy.assignmentName, 'Lab 3');
      expect(copy.expectedPages, 2);
      expect(copy.extraCc, isEmpty);
      expect(copy.removedCc, isEmpty);

      expect(pages.map((p) => p.pageNumber), [1, 2]);
      expect(pages.map((p) => p.id), isNot(contains(first.id)));
      expect(copy.confirmedDuplicates, {
        DuplicatePair.pairKey(pages[0].id, pages[1].id),
      });
      expect(pages[0].isProcessed, isTrue);
      expect(pages[1].processedPath, isNull);
      for (final page in pages) {
        expect(page.originalPath, startsWith('$newId'));
        expect(File(images.absolute(page.originalPath)).existsSync(), isTrue);
      }
      expect(
        File(images.absolute(pages[0].processedPath!)).readAsStringSync(),
        'cropped page one',
      );

      // The first assignment is untouched.
      final original = (await repo.get(submissionId))!;
      expect(original.className, 'Chemistry');
      expect(File(session.imagePath(first)).existsSync(), isTrue);
    });
  });
}
