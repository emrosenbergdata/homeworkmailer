// Prints the image-quality scores and duplicate-match scores for a folder of
// photos, using exactly the same code as the app, so thresholds in
// lib/imaging/quality.dart and lib/imaging/features.dart can be tuned on
// real homework photos.
//
// Usage (from the project folder):
//   dart run tool/calibrate.dart C:\path\to\photos
//
// Suggested test set: sharp pages, deliberately blurry pages, dark and
// over-bright pages, the same page photographed twice (also rotated, from
// a different angle and in different light), and different pages from the
// same worksheet.

import 'dart:io';

import 'package:homeworkmailer/imaging/features.dart';
import 'package:homeworkmailer/imaging/page_analyzer.dart';
import 'package:path/path.dart' as p;

void main(List<String> args) {
  if (args.length != 1 || !Directory(args.single).existsSync()) {
    stderr.writeln('Usage: dart run tool/calibrate.dart <folder of photos>');
    exit(64);
  }
  const config = ImagingConfig();
  final files =
      Directory(args.single)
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

  final names = <String>[];
  final results = <PageAnalysis>[];
  stdout.writeln('file\tblur\tbrightness\tcontrast\tpoints\tms\tissues');
  for (final file in files) {
    try {
      final timer = Stopwatch()..start();
      final a = analyzeImageFile(file.path, config);
      names.add(p.basename(file.path));
      results.add(a);
      final issues = a.issues
          .map((i) => '${i.kind.name}:${i.severity.name}')
          .join(' ');
      stdout.writeln(
        '${p.basename(file.path)}\t'
        '${a.metrics.blurScore.toStringAsFixed(1)}\t'
        '${a.metrics.brightness.toStringAsFixed(1)}\t'
        '${a.metrics.contrast.toStringAsFixed(1)}\t'
        '${a.features.length}\t'
        '${timer.elapsedMilliseconds}\t'
        '${issues.isEmpty ? '-' : issues}',
      );
    } on Object catch (e) {
      stdout.writeln('${p.basename(file.path)}\tERROR: $e');
    }
  }

  final t = config.duplicates;
  stdout
    ..writeln()
    ..writeln(
      'Pairwise matches. Duplicate if agreeing points >= '
      '${t.minInliers} and spread >= ${t.minSpread}.',
    )
    ..writeln('first\tsecond\tpaired\tagreeing\tspread\tms\tduplicate?');
  for (var i = 0; i < results.length; i++) {
    for (var j = i + 1; j < results.length; j++) {
      final timer = Stopwatch()..start();
      final m = compareFeatures(results[i].features, results[j].features, t);
      stdout.writeln(
        '${names[i]}\t${names[j]}\t${m.pairs}\t${m.inliers}\t'
        '${m.spread.toStringAsFixed(2)}\t${timer.elapsedMilliseconds}\t'
        '${m.isDuplicate ? 'YES' : 'no'}',
      );
    }
  }
}
