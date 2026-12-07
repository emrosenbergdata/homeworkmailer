import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/app.dart';
import 'package:homeworkmailer/data/app_database.dart';
import 'package:homeworkmailer/data/models.dart';
import 'package:homeworkmailer/state/app_state.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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

  Widget app() => ChangeNotifierProvider.value(
        value: state,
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

  testWidgets('after setup, home shows classes and missing setup items',
      (tester) async {
    await openState(tester);
    await tester.runAsync(() async {
      await state.saveProfile(
        const StudentProfile(firstName: 'Sam', lastName: 'Lee'),
      );
      await state.saveClass(const SchoolClass(
        subjectName: 'Chemistry',
        teacherEmail: 'ray@school.org',
      ));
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
}
