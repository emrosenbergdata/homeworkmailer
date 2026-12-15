import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/data/app_database.dart';
import 'package:homeworkmailer/data/models.dart';
import 'package:homeworkmailer/data/repositories.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late AppDatabase database;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
  });

  tearDown(() => database.close());

  test('schema version is recorded', () async {
    expect(await database.db.getVersion(), AppDatabase.schemaVersion);
  });

  group('ProfileRepository', () {
    test('returns null before setup, then saves and updates', () async {
      final repo = ProfileRepository(database.db);
      expect(await repo.load(), isNull);

      await repo.save(
        const StudentProfile(
          firstName: ' Sam ',
          lastName: 'Lee',
          schoolName: '  ',
        ),
      );
      var profile = (await repo.load())!;
      expect(profile.fullName, 'Sam Lee');
      expect(profile.schoolName, isNull);

      await repo.save(
        const StudentProfile(firstName: 'Sam', lastName: 'Lee', grade: '7'),
      );
      profile = (await repo.load())!;
      expect(profile.grade, '7');
    });
  });

  group('ClassRepository', () {
    late ClassRepository repo;
    setUp(() => repo = ClassRepository(database.db));

    test('saves a class with extra teachers and CCs', () async {
      final id = await repo.save(
        const SchoolClass(
          subjectName: 'Chemistry',
          teacherName: 'Ms. Ray',
          teacherEmail: 'ray@school.org',
          additionalTeacherEmails: ['aide@school.org'],
          ccEmails: ['tutor@gmail.com', 'coach@x.org'],
        ),
      );

      final classes = await repo.list();
      expect(classes, hasLength(1));
      final c = classes.single;
      expect(c.id, id);
      expect(c.subjectName, 'Chemistry');
      expect(c.teacherEmail, 'ray@school.org');
      expect(c.additionalTeacherEmails, ['aide@school.org']);
      expect(c.ccEmails, ['tutor@gmail.com', 'coach@x.org']);
      expect(c.active, isTrue);
      expect(c.hasValidTeacherEmail, isTrue);
    });

    test('updating replaces the recipient lists', () async {
      final id = await repo.save(
        const SchoolClass(subjectName: 'English', ccEmails: ['old@x.com']),
      );
      await repo.save(
        SchoolClass(
          id: id,
          subjectName: 'English 7',
          teacherEmail: 'new@school.org',
          ccEmails: const ['new@x.com'],
        ),
      );

      final c = (await repo.list()).single;
      expect(c.subjectName, 'English 7');
      expect(c.ccEmails, ['new@x.com']);
    });

    test('new classes go to the end; reorder and archive work', () async {
      final a = await repo.save(const SchoolClass(subjectName: 'A'));
      final b = await repo.save(const SchoolClass(subjectName: 'B'));
      final c = await repo.save(const SchoolClass(subjectName: 'C'));
      expect((await repo.list()).map((x) => x.subjectName), ['A', 'B', 'C']);

      await repo.reorder([c, a, b]);
      expect((await repo.list()).map((x) => x.subjectName), ['C', 'A', 'B']);

      await repo.setActive(a, active: false);
      final archived = (await repo.list()).firstWhere((x) => x.id == a);
      expect(archived.active, isFalse);
    });

    test('deleting a class also deletes its recipients', () async {
      final id = await repo.save(
        const SchoolClass(subjectName: 'History', ccEmails: ['a@x.com']),
      );
      await repo.delete(id);
      expect(await repo.list(), isEmpty);
      final leftovers = await database.db.query('class_recipients');
      expect(leftovers, isEmpty);
    });
  });

  group('GlobalCcRepository', () {
    test('add, toggle and delete', () async {
      final repo = GlobalCcRepository(database.db);
      final mom = await repo.add('mom@gmail.com');
      await repo.add('dad@gmail.com');

      await repo.setEnabled(mom, enabled: false);
      var list = await repo.list();
      expect(list.map((r) => r.email), ['mom@gmail.com', 'dad@gmail.com']);
      expect(list.first.enabled, isFalse);

      await repo.delete(mom);
      list = await repo.list();
      expect(list.map((r) => r.email), ['dad@gmail.com']);
    });
  });

  test('SettingsRepository stores and overwrites values', () async {
    final repo = SettingsRepository(database.db);
    expect(await repo.get('k'), isNull);
    await repo.set('k', 'one');
    await repo.set('k', 'two');
    expect(await repo.get('k'), 'two');
  });
}
