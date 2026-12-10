import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/imaging/hashing.dart';
import 'package:homeworkmailer/imaging/luma.dart';
import 'package:homeworkmailer/imaging/page_analyzer.dart';
import 'package:homeworkmailer/imaging/quality.dart';
import 'package:image/image.dart' as img;

/// A fake "homework page": light paper with dark handwriting-like strokes.
img.Image fakePage(int seed, {int width = 600, int height = 800, int paper = 235}) {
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
      final a = analyzeImage(fakePage(1), config);
      expect(a.issues, isEmpty, reason: 'blur=${a.metrics.blurScore}');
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
      expect(
        a.issues.map((i) => i.kind),
        contains(QualityIssueKind.tooBright),
      );
    });

    test('messages name the page', () {
      const issue = QualityIssue(QualityIssueKind.blurry, IssueSeverity.fail);
      expect(issue.message(3), contains('Page 3'));
    });
  });

  group('duplicate fingerprints', () {
    final t = config.duplicates;
    final original = analyzeImage(fakePage(7), config).fingerprint;

    test('identical photo matches', () {
      final again = analyzeImage(fakePage(7), config).fingerprint;
      expect(original.matches(again, t), isTrue);
    });

    test('same page in different light matches', () {
      final dimmer = analyzeImage(fakePage(7, paper: 200), config).fingerprint;
      expect(original.matches(dimmer, t), isTrue);
    });

    test('same page upside down or sideways matches', () {
      for (final angle in [90, 180, 270]) {
        final rotated = analyzeImage(
          img.copyRotate(fakePage(7), angle: angle),
          config,
        ).fingerprint;
        expect(original.matches(rotated, t), isTrue, reason: '$angle°');
      }
    });

    test('same page slightly smaller (camera further away) matches', () {
      final resized = analyzeImage(
        img.copyResize(fakePage(7), width: 450),
        config,
      ).fingerprint;
      expect(original.matches(resized, t), isTrue);
    });

    test('different pages of the same layout do not match', () {
      for (var seed = 8; seed < 14; seed++) {
        final other = analyzeImage(fakePage(seed), config).fingerprint;
        expect(original.matches(other, t), isFalse, reason: 'seed $seed');
      }
    });

    test('fingerprints survive saving and loading', () {
      final restored = PageFingerprint.decode(
        original.encodePHashes(),
        original.encodeDHashes(),
      );
      expect(restored.matches(original, t), isTrue);
      expect(restored.pHashes.first.toHex(), original.pHashes.first.toHex());
    });
  });

  test('ImageHash distance counts differing bits', () {
    final a = ImageHash.fromBits([true, false, true, false, true, true, true, true]);
    final b = ImageHash.fromBits([true, true, true, false, false, true, true, true]);
    expect(a.distance(b), 2);
    expect(ImageHash.fromHex(a.toHex()).distance(a), 0);
  });
}
