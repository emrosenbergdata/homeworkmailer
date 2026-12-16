import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/app.dart';
import 'package:homeworkmailer/data/app_database.dart';
import 'package:homeworkmailer/data/image_store.dart';
import 'package:homeworkmailer/data/models.dart';
import 'package:homeworkmailer/data/repositories.dart';
import 'package:homeworkmailer/email/email_provider.dart';
import 'package:homeworkmailer/services/services.dart';
import 'package:homeworkmailer/services/speech.dart';
import 'package:homeworkmailer/state/app_state.dart';
import 'package:homeworkmailer/ui/export_screen.dart';
import 'package:homeworkmailer/ui/settings/email_account_screen.dart';
import 'package:homeworkmailer/ui/settings/global_cc_screen.dart';
import 'package:homeworkmailer/services/mail_domain.dart';
import 'package:homeworkmailer/ui/settings/photo_storage_screen.dart';
import 'package:homeworkmailer/services/storage_space.dart';
import 'package:homeworkmailer/ui/settings/voice_screen.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fakes.dart';

void main() {
  late AppDatabase database;
  late AppState state;

  setUpAll(sqfliteFfiInit);

  Future<void> openState(WidgetTester tester) async {
    await tester.runAsync(() async {
      database = await AppDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      state = AppState(database);
      await state.load();
    });
  }

  final speaker = RecordingSpeaker();
  final email = FakeEmailProvider();

  Widget app() => MultiProvider(
    providers: [
      Provider<Services>.value(
        value: Services(
          images: ImageStore(Directory.systemTemp),
          speaker: speaker,
          analyze: (_, _) => throw UnimplementedError(),
          email: email,
        ),
      ),
      ChangeNotifierProvider<AppState>.value(value: state),
    ],
    child: const HomeworkMailerApp(),
  );

  tearDown(() => database.close());

  testWidgets('first launch shows the setup wizard', (tester) async {
    await openState(tester);
    await tester.pumpWidget(app());
    expect(find.text('Welcome to HomeworkMailer'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('About the student'), findsOneWidget);

    // Required name fields block moving on.
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('Enter the student’s first name.'), findsOneWidget);
  });

  testWidgets('setup wizard can add several classes at once', (tester) async {
    await openState(tester);
    await tester.pumpWidget(app());

    Future<void> tapText(String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    Future<void> enter(String label, String value) async {
      final field = find.widgetWithText(TextFormField, label);
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }

    await tapText('Next');
    await enter('First name *', 'Sam');
    await enter('Last name *', 'Lee');
    await tapText('Next');

    // First class added with the Add Class button.
    await enter('Class or subject *', 'Chemistry');
    await enter('Teacher email *', 'ray@school.org');
    await tapText('Add Class');
    expect(find.text('Chemistry'), findsOneWidget);

    // Second class left in the fields is added automatically on Next.
    await enter('Class or subject *', 'English');
    await enter('Teacher name (optional)', 'Mr. Li');
    await enter('Teacher email *', 'li@school.org');
    await tapText('Next');

    await tapText('Next'); // skip CC
    await tester.runAsync(() async {
      await tester.tap(find.text('Finish'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    expect(state.classes.map((c) => c.subjectName), ['Chemistry', 'English']);
    expect(state.classes.last.teacherName, 'Mr. Li');
    expect(find.text('Hi, Sam!'), findsOneWidget);
  });

  testWidgets('new assignment: pick class, name and page count', (
    tester,
  ) async {
    await openState(tester);
    await tester.runAsync(() async {
      await state.saveProfile(
        const StudentProfile(firstName: 'Sam', lastName: 'Lee'),
      );
      await state.saveClass(
        const SchoolClass(
          subjectName: 'Chemistry',
          teacherEmail: 'ray@school.org',
        ),
      );
      await state.addGlobalCc('mom@gmail.com');
      await state.completeSetup();
    });
    await tester.pumpWidget(app());

    await tester.tap(find.text('Submit an Assignment'));
    await tester.pumpAndSettle();

    // The only class is preselected, with its teacher and default CC shown.
    expect(find.text('Goes to: ray@school.org'), findsOneWidget);
    expect(find.text('mom@gmail.com'), findsOneWidget);

    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.byTooltip('One more page'));
    await tester.tap(find.byTooltip('One more page'));
    await tester.pump();
    expect(find.text('3'), findsOneWidget);

    // Assignment name is required.
    await tester.ensureVisible(find.text('Start Taking Photos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start Taking Photos'));
    await tester.pump();
    expect(find.text('Enter the assignment name.'), findsOneWidget);
  });

  testWidgets('after setup, home shows classes and missing setup items', (
    tester,
  ) async {
    await openState(tester);
    await tester.runAsync(() async {
      await state.saveProfile(
        const StudentProfile(firstName: 'Sam', lastName: 'Lee'),
      );
      await state.saveClass(
        const SchoolClass(
          subjectName: 'Chemistry',
          teacherEmail: 'ray@school.org',
        ),
      );
      await state.completeSetup();
    });

    await tester.pumpWidget(app());
    expect(find.text('Hi, Sam!'), findsOneWidget);
    expect(find.text('Chemistry'), findsOneWidget);
    expect(find.text('Submit an Assignment'), findsOneWidget);
    // Gmail isn't connected yet, so that is listed as a missing item.
    expect(find.textContaining('Gmail'), findsOneWidget);
    expect(find.text('Add the student’s name.'), findsNothing);
  });

  group('student email account', () {
    Widget accountScreen() => MultiProvider(
      providers: [
        Provider<Services>.value(
          value: Services(
            images: ImageStore(Directory.systemTemp),
            speaker: speaker,
            analyze: (_, _) => throw UnimplementedError(),
            email: email,
          ),
        ),
        ChangeNotifierProvider<AppState>.value(value: state),
      ],
      child: const MaterialApp(home: EmailAccountScreen()),
    );

    setUp(() {
      email
        ..nextAccount = const EmailAccount(
          provider: EmailProviderType.gmail,
          email: 'sam@gmail.com',
        )
        ..failure = null
        ..disconnected.clear();
    });

    testWidgets('connecting asks the student to confirm the account', (
      tester,
    ) async {
      await openState(tester);
      await tester.pumpWidget(accountScreen());
      expect(find.text('Not connected'), findsOneWidget);

      await tester.tap(find.text('Connect Gmail'));
      await tester.pumpAndSettle();
      expect(find.text('Send from this account?'), findsOneWidget);
      expect(find.textContaining('sam@gmail.com'), findsOneWidget);

      await tester.tap(find.text('Yes, it’s the student’s'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(state.emailAccount?.email, 'sam@gmail.com');
      expect(find.text('Ready to send'), findsOneWidget);
      expect(find.text('Disconnect'), findsOneWidget);
    });

    testWidgets('a parent CC address is refused as the sender', (tester) async {
      await openState(tester);
      await tester.runAsync(() => state.addGlobalCc('parent@gmail.com'));
      email.nextAccount = const EmailAccount(
        provider: EmailProviderType.gmail,
        email: 'parent@gmail.com',
      );
      await tester.pumpWidget(accountScreen());

      await tester.tap(find.text('Connect Gmail'));
      await tester.pumpAndSettle();
      expect(find.text('That’s a CC address'), findsOneWidget);
      expect(email.disconnected, ['parent@gmail.com']);
      expect(state.emailAccount, isNull);
    });

    testWidgets('a failed sign-in explains what to do', (tester) async {
      await openState(tester);
      email.failure = EmailAuthFailure.permissionNotGranted;
      await tester.pumpWidget(accountScreen());

      await tester.tap(find.text('Connect Gmail'));
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t connect'), findsOneWidget);
      expect(find.textContaining('IT administrator'), findsOneWidget);
      expect(state.emailAccount, isNull);
    });

    testWidgets('disconnecting forgets the account', (tester) async {
      await openState(tester);
      await tester.runAsync(() => state.setEmailAccount(email.nextAccount!));
      await tester.pumpWidget(accountScreen());
      await tester.pumpAndSettle();
      expect(find.text('sam@gmail.com'), findsOneWidget);

      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Disconnect'),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(email.disconnected, ['sam@gmail.com']);
      expect(state.emailAccount, isNull);
      expect(find.text('Not connected'), findsOneWidget);
    });
  });

  testWidgets('a chosen voice is played, saved and kept', (tester) async {
    await openState(tester);
    const us = SpeechVoice(name: 'en-us-x-one', locale: 'en-US');
    const uk = SpeechVoice(name: 'en-gb-x-two', locale: 'en-GB');
    final voiceSpeaker = RecordingSpeaker(available: const [us, uk]);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Services>.value(
            value: Services(
              images: ImageStore(Directory.systemTemp),
              speaker: voiceSpeaker,
              analyze: (_, _) => throw UnimplementedError(),
              email: email,
            ),
          ),
          ChangeNotifierProvider<AppState>.value(value: state),
        ],
        child: const MaterialApp(home: VoiceScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Phone’s default voice'), findsOneWidget);
    // Until the student chooses, the app's preferred voice is used.
    expect(state.speechVoice, SpeechVoice.preferred);

    await tester.tap(find.text('English (UK) – voice 1'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(voiceSpeaker.voicesUsed.last, uk);
    expect(state.speechVoice, uk);

    // Still chosen after the app restarts.
    final reloaded = AppState(database);
    await tester.runAsync(reloaded.load);
    expect(reloaded.speechVoice, uk);

    // Choosing the phone's voice sticks too; the preferred voice stays away.
    await tester.tap(find.text('Phone’s default voice'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(state.speechVoice, isNull);
    final again = AppState(database);
    await tester.runAsync(again.load);
    expect(again.speechVoice, isNull);
  });

  testWidgets('the assignment list is exported as a spreadsheet', (
    tester,
  ) async {
    await openState(tester);
    final shared = <String>[];
    final texts = <String>[];
    late Directory folder;
    await tester.runAsync(() async {
      folder = await Directory.systemTemp.createTemp('hm_export');
      final classId = await ClassRepository(
        database.db,
      ).save(const SchoolClass(subjectName: 'Math', teacherEmail: 't@s.org'));
      final id = await state.submissions.create(
        classId: classId,
        className: 'Math',
        assignmentName: 'Worksheet 3',
        expectedPages: 1,
      );
      await state.submissions.markSent(id, providerMessageId: 'abc');
    });
    addTearDown(() => folder.delete(recursive: true));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Services>.value(
            value: Services(
              images: ImageStore(Directory.systemTemp),
              speaker: speaker,
              analyze: (_, _) => throw UnimplementedError(),
              email: email,
              exportFolder: () async => folder,
              share: (paths, {required subject, required text}) async {
                shared.addAll(paths);
                texts.add(text);
              },
            ),
          ),
          ChangeNotifierProvider<AppState>.value(value: state),
        ],
        child: const MaterialApp(home: ExportScreen()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('There are no photos on this phone yet.'), findsOneWidget);

    await tester.tap(find.text('Spreadsheet (CSV)'));
    // Writing the file is real work: let it run until the share happens.
    for (var i = 0; i < 50 && shared.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pump();

    expect(shared, hasLength(1));
    expect(shared.single, endsWith('.csv'));
    expect(texts.single, contains('not proof'));
    final csv = await tester.runAsync(() => File(shared.single).readAsString());
    expect(csv, contains('Math,Worksheet 3'));
    expect(csv, contains('Sent (accepted by Gmail),abc'));
  });

  testWidgets('photo storage shows the choice, space and low-space advice', (
    tester,
  ) async {
    await openState(tester);
    late Directory folder;
    await tester.runAsync(() async {
      folder = await Directory.systemTemp.createTemp('hm_space');
    });
    addTearDown(() => folder.delete(recursive: true));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Services>.value(
            value: Services(
              images: ImageStore(folder),
              speaker: speaker,
              analyze: (_, _) => throw UnimplementedError(),
              email: email,
              storageSpace: () async => const StorageSpace(
                free: 1024 * 1024 * 1024,
                total: 10 * 1024 * 1024 * 1024,
              ),
            ),
          ),
          ChangeNotifierProvider<AppState>.value(value: state),
        ],
        child: const MaterialApp(home: PhotoStorageScreen()),
      ),
    );
    for (
      var i = 0;
      i < 100 && find.text('Measuring…').evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(
      find.textContaining('Photos are set to be deleted after 90 days'),
      findsOneWidget,
    );
    expect(
      find.text('Homework photos use 0 MB. You have 1.0 GB available.'),
      findsOneWidget,
    );
    expect(find.text(lowStorageAdvice), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Delete photos'), 200);
    await tester.tap(find.text('Delete photos'));
    await tester.pumpAndSettle();
    expect(
      find.text('There are no photos of sent assignments.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsNothing);
  });

  testWidgets('a new address is checked for typos and a working domain', (
    tester,
  ) async {
    await openState(tester);
    final checked = <String>[];
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<Services>.value(
            value: Services(
              images: ImageStore(Directory.systemTemp),
              speaker: speaker,
              analyze: (_, _) => throw UnimplementedError(),
              email: email,
              checkDomain: (domain) async {
                checked.add(domain);
                return domain == 'nomail.example'
                    ? DomainCheck.noMail
                    : DomainCheck.ok;
              },
            ),
          ),
          ChangeNotifierProvider<AppState>.value(value: state),
        ],
        child: const MaterialApp(home: GlobalCcScreen()),
      ),
    );

    Future<void> add(String address) async {
      await tester.enterText(find.byType(TextField), address);
      await tester.tap(find.byTooltip('Add'));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    // A likely typo: the fix is offered and used.
    await add('mom@gmial.com');
    expect(find.text('Did you mean…'), findsOneWidget);
    await tester.tap(find.text('Yes, fix it'));
    for (var i = 0; i < 20 && state.globalCc.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 500));
    expect(state.globalCc.map((r) => r.email), ['mom@gmail.com']);
    expect(checked, ['gmail.com']);

    // A domain that can't receive email is refused.
    await add('dad@nomail.example');
    expect(find.text('Check the address'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(state.globalCc, hasLength(1));
  });

  test('page numbers are not read as dates', () {
    expect(
      speakable('Page 3 may be a repeat of page 1. Page 4 May be too.'),
      'Page 3 might be a repeat of page 1. Page 4 might be too.',
    );
    expect(speakable('You may retake it.'), 'You may retake it.');
  });
}
