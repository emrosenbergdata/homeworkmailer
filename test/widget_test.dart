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
