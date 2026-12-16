// Runs the app's page finder on a folder of photos, using exactly the same
// code as the app, and writes what it found so the settings in
// lib/imaging/page_detect.dart can be checked on real homework photos.
//
// Usage (from the project folder):
//   dart run tool/page_detect.dart <folder of photos> <output folder>
//
// For each photo it writes <name>_found.jpg (the outline it found: green =
// cropped automatically, yellow = cropped but touches the photo's edge,
// orange = not sure, left for the student) and, when it would crop,
// <name>_crop.jpg (the straightened page).

import 'dart:io';

import 'package:homeworkmailer/imaging/page_detect.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

void main(List<String> args) {
  if (args.length != 2 || !Directory(args.first).existsSync()) {
    stderr.writeln(
      'Usage: dart run tool/page_detect.dart <folder of photos> <output folder>',
    );
    exit(64);
  }
  final out = Directory(args[1])..createSync(recursive: true);
  final files =
      Directory(args.first)
          .listSync()
          .whereType<File>()
          .where(
            (f) => RegExp(
              r'\.(jpe?g|png)$',
              caseSensitive: false,
            ).hasMatch(f.path),
          )
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  const settings = PageDetectSettings();
  stdout.writeln('file\tresult\tms\tcorners');
  for (final file in files) {
    final name = p.basenameWithoutExtension(file.path);
    final decoded = img.decodeImage(file.readAsBytesSync());
    if (decoded == null) {
      stdout.writeln('$name\tunreadable');
      continue;
    }
    final photo = img.bakeOrientation(decoded);
    final timer = Stopwatch()..start();
    final found = detectPage(photo, settings);
    final detectMs = timer.elapsedMilliseconds;
    stdout.writeln(
      '$name\t${found.find.name}\t$detectMs\t'
      'area ${found.paperArea.toStringAsFixed(2)} edges '
      '${found.edgeCover.map((c) => c.toStringAsFixed(2)).join('/')}'
      '${found.mayBeCutOff(settings) ? ' CUT-OFF WARNING' : ''}\t'
      '${found.corners?.toJson() ?? '-'}',
    );

    final preview = img.copyResize(
      photo,
      width: photo.width >= photo.height ? 800 : null,
      height: photo.width >= photo.height ? null : 800,
    );
    final corners = found.corners;
    if (corners != null) {
      final colour = switch (found.find) {
        PageFind.found => img.ColorRgb8(0, 200, 0),
        PageFind.touchesEdge => img.ColorRgb8(220, 200, 0),
        _ => img.ColorRgb8(255, 140, 0),
      };
      final pts = [
        for (final c in corners.points)
          (
            (c.$1 * (preview.width - 1)).round(),
            (c.$2 * (preview.height - 1)).round(),
          ),
      ];
      for (var k = 0; k < 4; k++) {
        final a = pts[k];
        final b = pts[(k + 1) % 4];
        img.drawLine(
          preview,
          x1: a.$1,
          y1: a.$2,
          x2: b.$1,
          y2: b.$2,
          color: colour,
          thickness: 4,
        );
      }
    }
    File(p.join(out.path, '${name}_found.jpg'))
        .writeAsBytesSync(img.encodeJpg(preview, quality: 80));
    if (corners != null && found.find.canCropAutomatically) {
      timer.reset();
      final page = warpPage(photo, corners, settings);
      stdout.writeln(
        '\tcrop ${page.width}x${page.height} in ${timer.elapsedMilliseconds} ms',
      );
      File(p.join(out.path, '${name}_crop.jpg'))
          .writeAsBytesSync(img.encodeJpg(page, quality: 85));
    }
  }
}
