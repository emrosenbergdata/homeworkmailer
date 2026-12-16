import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/imaging/features.dart';
import 'package:homeworkmailer/imaging/luma.dart';
import 'package:homeworkmailer/imaging/page_analyzer.dart';
import 'package:homeworkmailer/imaging/quality.dart';
import 'package:image/image.dart' as img;

/// A fake "homework page": light paper with dark handwriting-like strokes.
img.Image fakePage(
  int seed, {
  int width = 600,
  int height = 800,
  int paper = 235,
}) {
  final random = Random(seed);
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(paper, paper, paper - 5));
  for (var line = 0; line < 22; line++) {
    final y = 60 + line * 32;
    var x = 40 + random.nextInt(40);
    while (x < width - 60) {
      final wordLength = 20 + random.nextInt(70);
      img.fillRect(
        image,
        x1: x,
        y1: y + random.nextInt(6),
        x2: x + wordLength,
        y2: y + 10 + random.nextInt(8),
        color: img.ColorRgb8(30, 30, 60),
      );
      x += wordLength + 12 + random.nextInt(25);
    }
  }
  return image;
}

void main() {
  const config = ImagingConfig();

  group('Luma', () {
    test('rotate 90 moves the top-left corner to the top-right', () {
      final l = Luma.generate(3, 2, (x, y) => (y * 3 + x).toDouble());
      final r = l.rotate(1);
      expect(r.width, 2);
      expect(r.height, 3);
      expect(r.at(1, 0), l.at(0, 0));
      expect(l.rotate(4).data, l.data);
    });

    test('resize averages blocks', () {
      final l = Luma.generate(4, 4, (x, y) => x < 2 ? 0 : 100);
      final s = l.resize(2, 2);
      expect(s.data, [0, 100, 0, 100]);
    });
  });

  group('quality checks', () {
    test('a clear page passes', () {
      final a = analyzeImage(onDesk(fakePage(1)), config);
      expect(a.issues, isEmpty, reason: 'blur=${a.metrics.blurScore}');
    });

    test('a page filling the photo may be cut off: its edges are hidden', () {
      final a = analyzeImage(fakePage(1), config);
      expect(a.issues.map((i) => i.kind), [QualityIssueKind.edgesHidden]);
      expect(a.issues.single.isFail, isFalse);
      expect(
        a.issues.single.message(3),
        contains('the table is too light to see the page’s edges'),
      );
    });

    test('a page on a dark desk is judged on the page, not the desk', () {
      final photo = onDesk(fakePage(1), scale: 0.6, left: 250, top: 250);
      final desk = img.Image(width: 1000, height: 1100);
      img.fill(desk, color: img.ColorRgb8(30, 25, 20));
      final onDark = img.compositeImage(
        desk,
        img.copyCrop(photo, x: 250, y: 250, width: 360, height: 480),
        dstX: 250,
        dstY: 250,
      );
      // The whole photo is dark…
      final whole = measureQuality(Luma.fromImage(onDark));
      expect(whole.brightness, lessThan(config.quality.warnDark));
      // …but the page is found and judged on its own.
      final a = analyzeImage(onDark, config);
      expect(a.pageFind.canCropAutomatically, isTrue);
      expect(
        a.issues.map((i) => i.kind),
        isNot(contains(QualityIssueKind.tooDark)),
      );
      expect(a.metrics.brightness, greaterThan(config.quality.warnDark));
    });

    test('a blurred page is flagged blurry', () {
      final blurred = img.gaussianBlur(fakePage(1), radius: 12);
      final a = analyzeImage(blurred, config);
      expect(
        a.issues.map((i) => i.kind),
        contains(QualityIssueKind.blurry),
        reason: 'blur=${a.metrics.blurScore}',
      );
    });

    test('a very dark page fails', () {
      final dark = img.Image(width: 400, height: 600);
      img.fill(dark, color: img.ColorRgb8(15, 15, 15));
      final a = analyzeImage(dark, config);
      expect(
        a.issues.any((i) => i.kind == QualityIssueKind.tooDark && i.isFail),
        isTrue,
      );
    });

    test('a blank white page is flagged too bright', () {
      final white = img.Image(width: 400, height: 600);
      img.fill(white, color: img.ColorRgb8(252, 252, 252));
      final a = analyzeImage(white, config);
      expect(a.issues.map((i) => i.kind), contains(QualityIssueKind.tooBright));
    });

    test('messages name the page', () {
      const issue = QualityIssue(QualityIssueKind.blurry, IssueSeverity.fail);
      expect(issue.message(3), contains('Page 3'));
    });
  });

  group('duplicate detection', () {
    final t = config.duplicates;
    PageFeatures features(img.Image photo) =>
        analyzeImage(photo, config).features;
    bool same(PageFeatures a, PageFeatures b) =>
        compareFeatures(a, b, t).isDuplicate;

    final page = textPage(7);
    final original = features(onDesk(page));

    test('identical photo matches', () {
      expect(same(original, features(onDesk(page))), isTrue);
    });

    test('same page placed elsewhere in the frame matches', () {
      final moved = onDesk(page, left: 260, top: 40, scale: 0.85);
      expect(same(original, features(moved)), isTrue);
    });

    test('same page upside down or sideways matches', () {
      for (final angle in [90, 180, 270]) {
        final rotated = img.copyRotate(onDesk(page, left: 90), angle: angle);
        expect(same(original, features(rotated)), isTrue, reason: '$angle°');
      }
    });

    test('same page tilted a little matches', () {
      final tilted = img.copyRotate(onDesk(page, top: 150), angle: 8);
      expect(same(original, features(tilted)), isTrue);
    });

    test('same page in dimmer light matches', () {
      final dim = img.adjustColor(onDesk(page), brightness: 0.8);
      expect(same(original, features(dim)), isTrue);
    });

    test('different pages do not match', () {
      for (var seed = 8; seed < 12; seed++) {
        final other = features(onDesk(textPage(seed)));
        final m = compareFeatures(original, other, t);
        expect(
          m.isDuplicate,
          isFalse,
          reason: 'seed $seed: ${m.inliers} agreeing points',
        );
      }
    });

    test('features survive saving and loading', () {
      final restored = PageFeatures.decode(original.encode());
      expect(restored.length, original.length);
      expect(restored.xs, original.xs);
      expect(restored.descriptors, original.descriptors);
      expect(same(restored, original), isTrue);
    });
  });
}

/// A page of random printed text, like a worksheet.
img.Image textPage(int seed) {
  final random = Random(seed);
  const letters =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  final page = img.Image(width: 600, height: 800);
  img.fill(page, color: img.ColorRgb8(240, 240, 235));
  for (var y = 40; y < 760; y += 34) {
    final text = String.fromCharCodes([
      for (var i = 0; i < 40; i++)
        random.nextInt(6) == 0
            ? 32
            : letters.codeUnitAt(random.nextInt(letters.length)),
    ]);
    img.drawString(
      page,
      text,
      font: img.arial24,
      x: 30,
      y: y,
      color: img.ColorRgb8(20, 20, 40),
    );
  }
  return page;
}

/// A "photo" of [page] lying on a desk, at a given place and size.
img.Image onDesk(
  img.Image page, {
  int left = 150,
  int top = 100,
  double scale = 1,
}) {
  final photo = img.Image(width: 1000, height: 1100);
  img.fill(photo, color: img.ColorRgb8(170, 150, 120));
  final sized = scale == 1
      ? page
      : img.copyResize(page, width: (page.width * scale).round());
  return img.compositeImage(photo, sized, dstX: left, dstY: top);
}
