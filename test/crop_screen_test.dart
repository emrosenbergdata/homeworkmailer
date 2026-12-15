import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/imaging/page_analyzer.dart';
import 'package:homeworkmailer/ui/assignment/crop_screen.dart';
import 'package:homeworkmailer/ui/theme.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory temp;
  late String photoPath;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hm_crop');
    final photo = img.Image(width: 300, height: 400);
    img.fill(photo, color: img.ColorRgb8(200, 200, 200));
    photoPath = '${temp.path}/photo.jpg';
    File(photoPath).writeAsBytesSync(img.encodeJpg(photo));
  });

  tearDown(() => temp.delete(recursive: true));

  testWidgets('shows the photo, instructions and buttons', (tester) async {
    PageCorners? result;
    await tester.pumpWidget(
      MaterialApp(
        // The real theme: its full-width buttons once broke this screen.
        theme: buildAppTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.push<PageCorners>(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      CropScreen(imagePath: photoPath, pageNumber: 1),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.text('Drag the circles onto the corners of the page.'),
      findsOneWidget,
    );
    await tester.runAsync(() async {
      // Let the photo load.
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    await tester.pump();

    expect(
      find.text('Drag the circles onto the corners of the page.'),
      findsOneWidget,
    );
    expect(find.text('Done'), findsOneWidget);
    expect(find.bySemanticsLabel('Top-left corner'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.points.first.$1, closeTo(0.05, 1e-9));
  });
}
