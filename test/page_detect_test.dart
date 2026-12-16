import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/imaging/geometry.dart';
import 'package:homeworkmailer/imaging/page_detect.dart';
import 'package:image/image.dart' as img;

/// A wooden-table-coloured photo with a sheet of paper whose corners are
/// [corners] (pixels, TL, TR, BR, BL), with some "writing" on it.
img.Image photoWithPage(int width, int height, List<(double, double)> corners) {
  final photo = img.Image(width: width, height: height);
  img.fill(photo, color: img.ColorRgb8(120, 78, 45));
  img.fillPolygon(
    photo,
    vertices: [for (final c in corners) img.Point(c.$1, c.$2)],
    color: img.ColorRgb8(236, 236, 230),
  );
  // Lines of writing between the left and right sides.
  for (var f = 0.2; f < 0.85; f += 0.08) {
    (double, double) lerp((double, double) a, (double, double) b, double t) =>
        (a.$1 + (b.$1 - a.$1) * t, a.$2 + (b.$2 - a.$2) * t);
    final left = lerp(corners[0], corners[3], f);
    final right = lerp(corners[1], corners[2], f);
    final a = lerp(left, right, 0.15);
    final b = lerp(left, right, 0.8);
    img.drawLine(
      photo,
      x1: a.$1.round(),
      y1: a.$2.round(),
      x2: b.$1.round(),
      y2: b.$2.round(),
      color: img.ColorRgb8(40, 40, 60),
      thickness: 2,
    );
  }
  return photo;
}

void expectCorners(
  PageCorners? found,
  List<(double, double)> expected,
  int width,
  int height, {
  double tolerance = 0.02,
}) {
  expect(found, isNotNull);
  for (var i = 0; i < 4; i++) {
    final p = found!.points[i];
    expect(p.$1, closeTo(expected[i].$1 / width, tolerance), reason: 'x$i');
    expect(p.$2, closeTo(expected[i].$2 / height, tolerance), reason: 'y$i');
  }
}

/// Average position of the pixels that match [test].
(double, double) centreOf(img.Image image, bool Function(img.Pixel) test) {
  var sx = 0.0, sy = 0.0, n = 0;
  for (final p in image) {
    if (test(p)) {
      sx += p.x;
      sy += p.y;
      n++;
    }
  }
  expect(n, greaterThan(0));
  return (sx / n, sy / n);
}

void main() {
  group('detectPage', () {
    test('finds a tilted page lying on a table', () {
      const corners = [
        (180.0, 150.0),
        (820.0, 210.0),
        (760.0, 1180.0),
        (120.0, 1110.0),
      ];
      final found = detectPage(photoWithPage(960, 1280, corners));
      expect(found.find, PageFind.found);
      expectCorners(found.corners, corners, 960, 1280);
    });

    test('finds a page photographed at an angle (a trapezoid)', () {
      const corners = [
        (300.0, 200.0),
        (660.0, 200.0),
        (880.0, 1150.0),
        (80.0, 1150.0),
      ];
      final found = detectPage(photoWithPage(960, 1280, corners));
      expect(found.find, PageFind.found);
      expectCorners(found.corners, corners, 960, 1280);
    });

    test('is not fooled by glare joined to the page', () {
      const corners = [
        (180.0, 200.0),
        (760.0, 220.0),
        (790.0, 1000.0),
        (160.0, 1020.0),
      ];
      final photo = photoWithPage(960, 1280, corners);
      // A bright, ragged patch of glare on the table, touching the page's
      // lower right side.
      for (var i = 0; i < 4; i++) {
        img.fillCircle(
          photo,
          x: 800 + (i % 3) * 40,
          y: 900 + i * 22,
          radius: 45 + (i * 7) % 20,
          color: img.ColorRgb8(222, 220, 214),
        );
      }
      final found = detectPage(photo);
      expect(found.find, PageFind.found);
      expectCorners(found.corners, corners, 960, 1280);
    });

    test('warns when the page runs off the photo', () {
      // The bottom of the page is cut off by the photo's bottom edge.
      const corners = [
        (150.0, 200.0),
        (810.0, 220.0),
        (840.0, 1280.0),
        (120.0, 1280.0),
      ];
      final found = detectPage(photoWithPage(960, 1280, corners));
      expect(found.find, PageFind.touchesEdge);
      expect(found.find.canCropAutomatically, isTrue);
      expect(found.mayBeCutOff(), isTrue);
    });

    test('warns when a corner is cut off, even without four corners', () {
      // The top-right corner is outside the photo: five-sided in the photo.
      const corners = [
        (100.0, 120.0),
        (1100.0, -150.0),
        (900.0, 1200.0),
        (140.0, 1180.0),
      ];
      final found = detectPage(photoWithPage(960, 1280, corners));
      expect(found.mayBeCutOff(), isTrue);
    });

    test('warns when the page fills the whole photo', () {
      // Held too close: the page runs off every side.
      const corners = [
        (-60.0, -60.0),
        (1020.0, -60.0),
        (1020.0, 1340.0),
        (-60.0, 1340.0),
      ];
      final found = detectPage(photoWithPage(960, 1280, corners));
      expect(found.mayBeCutOff(), isTrue);
    });

    test('no cut-off warning for a whole page inside the photo', () {
      const corners = [
        (150.0, 200.0),
        (810.0, 220.0),
        (840.0, 1100.0),
        (120.0, 1080.0),
      ];
      expect(
        detectPage(photoWithPage(960, 1280, corners)).mayBeCutOff(),
        isFalse,
      );
    });

    test('does not crop a photo with no page in it', () {
      final photo = img.Image(width: 640, height: 480);
      img.fill(photo, color: img.ColorRgb8(120, 78, 45));
      final found = detectPage(photo);
      expect(found.find.canCropAutomatically, isFalse);
    });

    test('does not crop when the "page" is the whole photo', () {
      final photo = img.Image(width: 640, height: 480);
      img.fill(photo, color: img.ColorRgb8(236, 236, 230));
      img.fillRect(
        photo,
        x1: 200,
        y1: 200,
        x2: 260,
        y2: 260,
        color: img.ColorRgb8(30, 30, 30),
      );
      expect(detectPage(photo).find.canCropAutomatically, isFalse);
    });
  });

  group('warpPage', () {
    test('straightens the page and keeps its contents in place', () {
      const corners = [
        (200.0, 150.0),
        (800.0, 180.0),
        (780.0, 1000.0),
        (170.0, 960.0),
      ];
      final photo = photoWithPage(960, 1280, corners);
      // A red mark near the page's top-left corner, a blue one near its
      // bottom-right.
      img.fillCircle(
        photo,
        x: 240,
        y: 200,
        radius: 12,
        color: img.ColorRgb8(220, 0, 0),
      );
      img.fillCircle(
        photo,
        x: 740,
        y: 940,
        radius: 12,
        color: img.ColorRgb8(0, 0, 220),
      );
      final page = warpPage(
        photo,
        PageCorners([for (final c in corners) (c.$1 / 959, c.$2 / 1279)]),
      );
      // As big as the page's longest edges (here the bottom and right).
      expect(page.width, distance(corners[3], corners[2]).round());
      expect(page.height, distance(corners[1], corners[2]).round());
      // Corners of the result are paper, not table.
      for (final (x, y) in [
        (3, 3),
        (page.width - 4, 3),
        (3, page.height - 4),
        (page.width - 4, page.height - 4),
      ]) {
        expect(page.getPixel(x, y).r, greaterThan(200), reason: '($x, $y)');
      }
      // Each mark ends up where the page's own geometry says it should.
      final toPage = solveHomography(
        [for (final c in corners) c.$1],
        [for (final c in corners) c.$2],
        [0, page.width - 1, page.width - 1, 0],
        [0, 0, page.height - 1, page.height - 1],
      )!;
      final redAt = applyHomography(toPage, 240, 200)!;
      final blueAt = applyHomography(toPage, 740, 940)!;
      final redFound = centreOf(page, (p) => p.r > 150 && p.b < 80);
      final blueFound = centreOf(page, (p) => p.b > 150 && p.r < 80);
      expect(distance(redFound, redAt), lessThan(2));
      expect(distance(blueFound, blueAt), lessThan(2));
      expect(redFound.$1, lessThan(page.width * 0.2));
      expect(blueFound.$2, greaterThan(page.height * 0.8));
    });

    test('limits the size of the result', () {
      final photo = img.Image(width: 400, height: 300);
      final page = warpPage(
        photo,
        PageCorners.full,
        const PageDetectSettings(maxOutputSide: 200),
      );
      expect(page.width, 200);
      expect(page.height, 150);
    });
  });

  test('page corners survive saving and loading', () {
    final corners = PageCorners(const [
      (0.1, 0.2),
      (0.9, 0.15),
      (0.95, 0.9),
      (0.05, 0.85),
    ]);
    expect(PageCorners.fromJson(corners.toJson()).points, corners.points);
  });

  group('simplifyClosed', () {
    test('reduces a noisy rectangle to its four corners', () {
      final pts = <(double, double)>[];
      for (var x = 0; x < 100; x += 5) {
        pts.add((x.toDouble(), x.isEven ? 0.5 : 0));
      }
      for (var y = 0; y < 60; y += 5) {
        pts.add((100, y.toDouble()));
      }
      for (var x = 100; x > 0; x -= 5) {
        pts.add((x.toDouble(), 60));
      }
      for (var y = 60; y > 0; y -= 5) {
        pts.add((0, y.toDouble()));
      }
      final simple = simplifyClosed(pts, 2);
      expect(simple, hasLength(4));
      expect(simple, containsAll(const [(100.0, 60.0), (0.0, 60.0)]));
      expect(polygonArea(simple), closeTo(6000, 100));
    });
  });
}
