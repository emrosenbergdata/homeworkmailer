// Prints the image-quality scores and duplicate distances for a folder of
// photos, using exactly the same code as the app, so thresholds in
// lib/imaging/quality.dart and lib/imaging/page_analyzer.dart can be tuned
// on real homework photos.
//
// Usage (from the project folder):
//   dart run tool/calibrate.dart C:\path\to\photos
//
// Suggested test set: sharp pages, deliberately blurry pages, dark and
// over-bright pages, the same page photographed twice (also rotated and in
// different light), and different pages from the same worksheet.

import 'dart:io';

import 'package:homeworkmailer/imaging/page_analyzer.dart';
import 'package:path/path.dart' as p;

void main(List<String> args) {
  if (args.length != 1 || !Directory(args.single).existsSync()) {
    stderr.writeln('Usage: dart run tool/calibrate.dart <folder of photos>');
    exit(64);
  }
  const config = ImagingConfig();
  final files = Directory(args.single)
      .listSync()
      .whereType<File>()
      .where((f) => RegExp(r'\.(jpe?g|png)$', caseSensitive: false)
          .hasMatch(f.path))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  final names = <String>[];
  final results = <PageAnalysis>[];
  stdout.writeln('file\tblur\tbrightness\tcontrast\tissues');
  for (final file in files) {
    try {
      final a = analyzeImageFile(file.path, config);
      names.add(p.basename(file.path));
      results.add(a);
      final issues = a.issues
          .map((i) => '${i.kind.name}:${i.severity.name}')
          .join(' ');
      stdout.writeln('${p.basename(file.path)}\t'
          '${a.metrics.blurScore.toStringAsFixed(1)}\t'
          '${a.metrics.brightness.toStringAsFixed(1)}\t'
          '${a.metrics.contrast.toStringAsFixed(1)}\t'
          '${issues.isEmpty ? '-' : issues}');
    } on Object catch (e) {
      stdout.writeln('${p.basename(file.path)}\tERROR: $e');
    }
  }

  final t = config.duplicates;
  stdout
    ..writeln()
    ..writeln('Pairwise distances (smallest over 4 rotations). '
        'Duplicate if pHash <= ${t.maxPHashDistance} '
        'and dHash <= ${t.maxDHashDistance}.')
    ..writeln('first\tsecond\tpHash\tdHash\tduplicate?');
  for (var i = 0; i < results.length; i++) {
    for (var j = i + 1; j < results.length; j++) {
      final a = results[i].fingerprint;
      final b = results[j].fingerprint;
      var bestP = 999;
      var bestD = 999;
      for (var turns = 0; turns < 4; turns++) {
        final dp = a.pHashes[0].distance(b.pHashes[turns]);
        final dd = a.dHashes[0].distance(b.dHashes[turns]);
        if (dp + dd / 4 < bestP + bestD / 4) {
          bestP = dp;
          bestD = dd;
        }
      }
      stdout.writeln('${names[i]}\t${names[j]}\t$bestP\t$bestD\t'
          '${a.matches(b, t) ? 'YES' : 'no'}');
    }
  }
}
