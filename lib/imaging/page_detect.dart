import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'geometry.dart';

/// Finding the sheet of paper in a photo and straightening it (spec §4.1).
///
/// The paper is found as the largest bright, colourless region (writing on
/// it doesn't matter), four corners are fitted to it, and the result is only
/// trusted if the paper is clearly brighter than its surroundings along
/// every side. Otherwise the corners are only offered as a starting point
/// for cropping by hand. Tuned on real phone photos; see
/// tool/page_detect.dart.

/// Tunable settings for page detection.
class PageDetectSettings {
  const PageDetectSettings({
    this.workSize = 640,
    this.minArea = 0.12,
    this.sideOffset = 0.015,
    this.sideContrast = 8,
    this.minSideScore = 0.4,
    this.minMeanSideScore = 0.75,
    this.minSideScoreAtEdge = 0.6,
    this.edgeMargin = 0.01,
    this.maxBorderRun = 0.12,
    this.maxShortSideCover = 0.08,
    this.maxPaperArea = 0.9,
    this.maxOutputSide = 2400,
  });

  /// The photo is shrunk to this longest side for detection.
  final int workSize;

  /// The page must cover at least this fraction of the photo.
  final double minArea;

  /// How far inside/outside each side (fraction of the longest side) the
  /// brightness is compared.
  final double sideOffset;

  /// How much brighter (whiteness units, 0–255) the paper must be than just
  /// outside it for a point on a side to count.
  final double sideContrast;

  /// Every checked side must have at least this fraction of good points…
  final double minSideScore;

  /// …and on average this many.
  final double minMeanSideScore;

  /// Stricter minimum when the page touches the photo's edge, where it often
  /// merges with other white things.
  final double minSideScoreAtEdge;

  /// Points this close to the photo's edge (fraction of longest side) count
  /// as on the edge.
  final double edgeMargin;

  /// The page "touches the edge" if more than this fraction of its outline
  /// lies along the photo's edge.
  final double maxBorderRun;

  /// The page may be cut off if paper covers more than this fraction of the
  /// photo's top or bottom (its short sides). Students often fill the
  /// photo's width with the page, so the long sides aren't used.
  final double maxShortSideCover;

  /// …or if paper fills more than this fraction of the photo, so its edges
  /// can't all be seen.
  final double maxPaperArea;

  /// Cropped pages are at most this many pixels on their longest side.
  final int maxOutputSide;
}

enum PageFind {
  /// Page found with all four sides clear.
  found,

  /// Page found, but part of it runs along the photo's edge: something may
  /// be cut off.
  touchesEdge,

  /// A likely outline, but not certain enough to crop automatically.
  uncertain,

  /// No page-like region.
  none;

  bool get canCropAutomatically => this == found || this == touchesEdge;
}

/// Page corners as fractions (0–1) of the upright photo's width and height,
/// in the order top-left, top-right, bottom-right, bottom-left.
class PageCorners {
  PageCorners(List<(double, double)> points)
    : points = List.unmodifiable(points),
      assert(points.length == 4);

  factory PageCorners.fromJson(String json) {
    final v = (jsonDecode(json) as List).cast<num>();
    return PageCorners([
      for (var i = 0; i < 8; i += 2) (v[i].toDouble(), v[i + 1].toDouble()),
    ]);
  }

  /// The whole photo (no crop).
  static final full = PageCorners(const [(0, 0), (1, 0), (1, 1), (0, 1)]);

  final List<(double, double)> points;

  String toJson() => jsonEncode([
    for (final p in points) ...[_round(p.$1), _round(p.$2)],
  ]);

  static double _round(double v) => (v * 10000).round() / 10000;
}

class PageDetection {
  const PageDetection(
    this.find, [
    this.corners,
    this.edgeCover = const [0, 0, 0, 0],
    this.paperArea = 0,
    this.shortSideCover = 0,
  ]);

  final PageFind find;

  /// How much of each side of the photo (top, right, bottom, left) the
  /// paper-coloured region touches, 0–1.
  final List<double> edgeCover;

  /// Fraction of the photo the paper-coloured region covers.
  final double paperArea;

  /// Part of the page is probably outside the photo.
  bool mayBeCutOff([PageDetectSettings s = const PageDetectSettings()]) {
    if (find == PageFind.touchesEdge) return true;
    return shortSideCover > s.maxShortSideCover || paperArea > s.maxPaperArea;
  }

  /// The larger of [edgeCover] on the photo's two short sides (top and
  /// bottom of an upright portrait photo).
  final double shortSideCover;

  /// Null when [find] is [PageFind.none].
  final PageCorners? corners;
}

/// Finds the page in an upright photo.
PageDetection detectPage(img.Image photo, [PageDetectSettings? settings]) {
  final s = settings ?? const PageDetectSettings();
  final landscape = photo.width >= photo.height;
  final small = img.copyResize(
    photo,
    width: landscape ? s.workSize : null,
    height: landscape ? null : s.workSize,
    interpolation: img.Interpolation.average,
  );
  final w = small.width;
  final h = small.height;
  final white = _whiteness(small);

  // 1. Paper mask: blur so writing disappears, split bright from dark.
  final blurred = _gaussianBlur(white, w, h, 3);
  final mask = _otsuMask(blurred);
  final k = math.max(3, w ~/ 60) | 1;
  _close(mask, w, h, k);
  _open(mask, w, h, k);

  // 2. The largest region is the page candidate.
  final component = _largestComponent(mask, w, h);
  if (component == null) return const PageDetection(PageFind.none);
  final cover = component.edgeCover;
  final area = component.area / (w * h);
  // edgeCover is top, right, bottom, left.
  final shortSide = h >= w
      ? math.max(cover[0], cover[2])
      : math.max(cover[1], cover[3]);
  if (area < 0.1) {
    return PageDetection(PageFind.none, null, cover, area, shortSide);
  }

  // 3. Fit four corners to its outline, two ways: simplifying the outline
  // (follows the page when it stands alone), and extending its longest
  // straight runs (still finds the page when glare joins one side, since
  // glare rarely has straight edges).
  List<(double, double)>? simplified;
  final hull = convexHull(component.boundary);
  for (var i = 0; i < 30; i++) {
    final eps = 0.005 + i * (0.075 / 29);
    final poly = simplifyClosed(hull, eps * component.perimeter);
    if (poly.length == 4) {
      simplified = _orderCorners(poly);
      break;
    }
    if (poly.length < 4) break;
  }
  final fromLines = _quadFromStraightRuns(component.outline, w, h);

  // 4. Check the fit. The straight-run outline may correct a page that was
  // already found with confidence (e.g. glare joined to one side). It only
  // rescues an unsure photo if its outline is clear-cut all round, because
  // straight edges of other white things can fool it.
  final contrastMap = _gaussianBlur(white, w, h, 2);
  _Fit best;
  if (simplified != null) {
    best = _judge(simplified, contrastMap, w, h, s);
    if (fromLines != null) {
      final other = _judge(fromLines, contrastMap, w, h, s);
      final improves = best.find.canCropAutomatically
          ? other.find.canCropAutomatically &&
                other.meanScore > best.meanScore + 0.05
          : other.isClearCut;
      if (improves) best = other;
    }
  } else if (fromLines != null) {
    // Only a suggestion for cropping by hand.
    best = _Fit(fromLines, PageFind.uncertain, 0, 0);
  } else {
    // Something bright, but no clear four-cornered shape.
    return PageDetection(PageFind.uncertain, null, cover, area, shortSide);
  }
  final q = best.quad;
  final corners = PageCorners([for (final p in q) (p.$1 / w, p.$2 / h)]);
  return PageDetection(best.find, corners, cover, area, shortSide);
}

class _Fit {
  _Fit(this.quad, this.find, this.meanScore, this.minScore);

  final List<(double, double)> quad;
  final PageFind find;
  final double meanScore;
  final double minScore;

  /// Every side clearly paper against background, none on the photo's
  /// edge: hard for anything but a page to achieve.
  bool get isClearCut => find == PageFind.found && minScore >= 0.9;
}

/// How well outline [q] (TL, TR, BR, BL in work pixels) fits a page.
_Fit _judge(
  List<(double, double)> q,
  Float64List contrastMap,
  int w,
  int h,
  PageDetectSettings s,
) {
  final m = s.edgeMargin * math.max(w, h);
  bool onEdge((double, double) p) =>
      p.$1 <= m || p.$1 >= w - 1 - m || p.$2 <= m || p.$2 >= h - 1 - m;

  var edgeSamples = 0;
  for (var k = 0; k < 4; k++) {
    final a = q[k];
    final b = q[(k + 1) % 4];
    for (var i = 0; i < 50; i++) {
      final f = i / 49;
      if (onEdge((a.$1 + (b.$1 - a.$1) * f, a.$2 + (b.$2 - a.$2) * f))) {
        edgeSamples++;
      }
    }
  }
  final touchesEdge = edgeSamples / 200 > s.maxBorderRun;

  final centre = (
    q.map((p) => p.$1).reduce((a, b) => a + b) / 4,
    q.map((p) => p.$2).reduce((a, b) => a + b) / 4,
  );
  final checked = <double>[];
  for (var k = 0; k < 4; k++) {
    final a = q[k];
    final b = q[(k + 1) % 4];
    final mid = ((a.$1 + b.$1) / 2, (a.$2 + b.$2) / 2);
    final alongEdge = (onEdge(a) && onEdge(b)) || onEdge(mid);
    if (alongEdge) continue;
    checked.add(
      _sideScore(
        contrastMap,
        w,
        h,
        a,
        b,
        centre,
        s.sideOffset * math.max(w, h),
        s.sideContrast,
      ),
    );
  }
  final angles = [
    for (var k = 0; k < 4; k++) angleAt(q[(k + 3) % 4], q[k], q[(k + 1) % 4]),
  ];
  final shapeOk =
      angles.every((a) => a > 50 && a < 130) &&
      polygonArea(q) / (w * h) > s.minArea;
  final mean = checked.isEmpty
      ? 0.0
      : checked.reduce((a, b) => a + b) / checked.length;

  var ok =
      shapeOk &&
      checked.length >= 2 &&
      checked.reduce(math.min) >= s.minSideScore &&
      mean >= s.minMeanSideScore;
  if (ok && touchesEdge && checked.reduce(math.min) < s.minSideScoreAtEdge) {
    ok = false;
  }
  final find = !ok
      ? PageFind.uncertain
      : touchesEdge
      ? PageFind.touchesEdge
      : PageFind.found;
  return _Fit(q, find, mean, checked.isEmpty ? 0 : checked.reduce(math.min));
}

/// Finds the four longest straight runs along the outline and returns
/// where they cross (TL, TR, BR, BL), or null if they don't make a
/// four-sided shape inside the photo.
List<(double, double)>? _quadFromStraightRuns(
  List<(double, double)> outline,
  int w,
  int h,
) {
  if (outline.length < 40) return null;
  final size = math.max(w, h).toDouble();
  const tolerance = 1.5;
  final minSupport = (0.06 * size).round();
  final random = math.Random(1);
  var remaining = List.of(outline);
  final lines = <_Line>[];
  while (lines.length < 6 && remaining.length >= minSupport) {
    _Line? bestLine;
    var bestCount = 0;
    for (var t = 0; t < 400; t++) {
      final a = remaining[random.nextInt(remaining.length)];
      final b = remaining[random.nextInt(remaining.length)];
      if (distance(a, b) < 0.05 * size) continue;
      final line = _Line.through(a, b);
      var count = 0;
      for (final p in remaining) {
        if (line.distanceTo(p) <= tolerance) count++;
      }
      if (count > bestCount) {
        bestCount = count;
        bestLine = line;
      }
    }
    if (bestLine == null || bestCount < minSupport) break;
    final inliers = [
      for (final p in remaining)
        if (bestLine.distanceTo(p) <= tolerance) p,
    ];
    final fitted = _Line.fit(inliers);
    lines.add(fitted);
    remaining = [
      for (final p in remaining)
        if (fitted.distanceTo(p) > 2 * tolerance) p,
    ];
  }
  if (lines.length < 4) return null;

  // Two roughly parallel pairs: the strongest line, the strongest one
  // across it, and the strongest of the rest on each side.
  final first = lines.first;
  bool across(_Line a, _Line b) => a.angleTo(b) > 45;
  final crossing = lines.where((l) => across(l, first)).toList();
  final along = lines.skip(1).where((l) => !across(l, first)).toList();
  if (crossing.length < 2 || along.isEmpty) return null;
  final a1 = first;
  final b1 = crossing[0];
  // The partner must be far enough away to be the opposite side.
  final a2 = along.firstWhere(
    (l) => l.separationFrom(a1) > 0.2 * size,
    orElse: () => a1,
  );
  final b2 = crossing
      .skip(1)
      .firstWhere((l) => l.separationFrom(b1) > 0.2 * size, orElse: () => b1);
  if (identical(a2, a1) || identical(b2, b1)) return null;

  final points = <(double, double)>[];
  for (final a in [a1, a2]) {
    for (final b in [b1, b2]) {
      final p = a.intersect(b);
      if (p == null) return null;
      if (p.$1 < -2 || p.$2 < -2 || p.$1 > w + 1 || p.$2 > h + 1) return null;
      points.add((p.$1.clamp(0.0, w - 1.0), p.$2.clamp(0.0, h - 1.0)));
    }
  }
  final ordered = _orderCorners(points);
  if (ordered.toSet().length != 4) return null;
  final hull = convexHull(ordered);
  if (hull.length != 4) return null;
  return ordered;
}

/// A straight line a·x + b·y = c with (a, b) of length 1.
class _Line {
  _Line(this.a, this.b, this.c);

  factory _Line.through((double, double) p, (double, double) q) {
    final dx = q.$1 - p.$1;
    final dy = q.$2 - p.$2;
    final len = math.sqrt(dx * dx + dy * dy);
    final a = -dy / len;
    final b = dx / len;
    return _Line(a, b, a * p.$1 + b * p.$2);
  }

  /// Least-squares fit (perpendicular distances) to [points].
  factory _Line.fit(List<(double, double)> points) {
    var mx = 0.0, my = 0.0;
    for (final p in points) {
      mx += p.$1;
      my += p.$2;
    }
    mx /= points.length;
    my /= points.length;
    var sxx = 0.0, sxy = 0.0, syy = 0.0;
    for (final p in points) {
      final dx = p.$1 - mx;
      final dy = p.$2 - my;
      sxx += dx * dx;
      sxy += dx * dy;
      syy += dy * dy;
    }
    // Direction of the line = main axis of the points.
    final theta = 0.5 * math.atan2(2 * sxy, sxx - syy);
    final a = -math.sin(theta);
    final b = math.cos(theta);
    return _Line(a, b, a * mx + b * my);
  }

  final double a, b, c;

  double distanceTo((double, double) p) => (a * p.$1 + b * p.$2 - c).abs();

  /// Angle between the lines, 0–90 degrees.
  double angleTo(_Line o) {
    final cos = (a * o.a + b * o.b).abs().clamp(0.0, 1.0);
    return math.acos(cos) * 180 / math.pi;
  }

  /// Distance between two roughly parallel lines.
  double separationFrom(_Line o) {
    final sameWay = a * o.a + b * o.b >= 0;
    return (c - (sameWay ? o.c : -o.c)).abs();
  }

  (double, double)? intersect(_Line o) {
    final det = a * o.b - b * o.a;
    if (det.abs() < 1e-9) return null;
    return ((c * o.b - b * o.c) / det, (a * o.c - c * o.a) / det);
  }
}

/// Cuts out the page and straightens it (perspective correction). The
/// result is at most [PageDetectSettings.maxOutputSide] pixels long.
img.Image warpPage(
  img.Image photo,
  PageCorners corners, [
  PageDetectSettings? settings,
]) {
  final s = settings ?? const PageDetectSettings();
  final src = [
    for (final p in corners.points)
      (p.$1 * (photo.width - 1), p.$2 * (photo.height - 1)),
  ];
  var outW = math.max(distance(src[0], src[1]), distance(src[3], src[2]));
  var outH = math.max(distance(src[0], src[3]), distance(src[1], src[2]));
  final scale = math.min(1.0, s.maxOutputSide / math.max(outW, outH));
  final width = math.max(1, (outW * scale).round());
  final height = math.max(1, (outH * scale).round());

  final dst = [
    (0.0, 0.0),
    (width - 1.0, 0.0),
    (width - 1.0, height - 1.0),
    (0.0, height - 1.0),
  ];
  // Maps each output pixel back to the photo.
  final hm = solveHomography(
    [for (final p in dst) p.$1],
    [for (final p in dst) p.$2],
    [for (final p in src) p.$1],
    [for (final p in src) p.$2],
  );
  if (hm == null) throw ArgumentError('Page corners are degenerate');

  final rgb = photo.numChannels == 3 && photo.format == img.Format.uint8
      ? photo
      : photo.convert(numChannels: 3, format: img.Format.uint8);
  final pixels = rgb.getBytes(order: img.ChannelOrder.rgb);
  final pw = rgb.width;
  final ph = rgb.height;
  final out = img.Image(width: width, height: height);
  // A new 8-bit image stores its pixels as packed RGB rows.
  final outBytes = out.buffer.asUint8List();
  var o = 0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final p = applyHomography(hm, x.toDouble(), y.toDouble());
      var r = 255.0, g = 255.0, b = 255.0;
      if (p != null) {
        final sx = p.$1.clamp(0.0, pw - 1.001);
        final sy = p.$2.clamp(0.0, ph - 1.001);
        final x0 = sx.floor();
        final y0 = sy.floor();
        final fx = sx - x0;
        final fy = sy - y0;
        final i00 = (y0 * pw + x0) * 3;
        final i10 = i00 + 3;
        final i01 = i00 + pw * 3;
        final i11 = i01 + 3;
        double lerp(int c) {
          final top = pixels[i00 + c] * (1 - fx) + pixels[i10 + c] * fx;
          final bottom = pixels[i01 + c] * (1 - fx) + pixels[i11 + c] * fx;
          return top * (1 - fy) + bottom * fy;
        }

        r = lerp(0);
        g = lerp(1);
        b = lerp(2);
      }
      outBytes[o++] = r.round();
      outBytes[o++] = g.round();
      outBytes[o++] = b.round();
    }
  }
  return out;
}

// ---------------------------------------------------------------------------

/// "Whiteness" per pixel: lightness minus twice the colourfulness, in
/// OpenCV's 8-bit Lab units, so white paper scores high and wood, carpet
/// and skin low.
Float64List _whiteness(img.Image image) {
  final w = image.width;
  final out = Float64List(w * image.height);
  final rgb = image.convert(numChannels: 3, format: img.Format.uint8);
  final bytes = rgb.getBytes(order: img.ChannelOrder.rgb);
  for (var i = 0, j = 0; i < out.length; i++, j += 3) {
    final (l, a, b) = _lab(bytes[j], bytes[j + 1], bytes[j + 2]);
    out[i] = l - 2 * math.sqrt(a * a + b * b);
  }
  return out;
}

final Float64List _srgbToLinear = Float64List.fromList([
  for (var v = 0; v < 256; v++)
    v / 255 <= 0.04045
        ? v / 255 / 12.92
        : math.pow((v / 255 + 0.055) / 1.055, 2.4).toDouble(),
]);

/// sRGB → (L scaled to 0–255, a, b), like OpenCV's 8-bit Lab without the
/// +128 offset on a and b.
(double, double, double) _lab(int r8, int g8, int b8) {
  final r = _srgbToLinear[r8];
  final g = _srgbToLinear[g8];
  final b = _srgbToLinear[b8];
  final x = (0.412453 * r + 0.357580 * g + 0.180423 * b) / 0.950456;
  final y = 0.212671 * r + 0.715160 * g + 0.072169 * b;
  final z = (0.019334 * r + 0.119193 * g + 0.950227 * b) / 1.088754;
  double f(double t) =>
      t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;
  final fx = f(x);
  final fy = f(y);
  final fz = f(z);
  final l = y > 0.008856 ? 116 * fy - 16 : 903.3 * y;
  return (l * 255 / 100, 500 * (fx - fy), 200 * (fy - fz));
}

Float64List _gaussianBlur(Float64List src, int w, int h, double sigma) {
  // Same reach as OpenCV's kernel for floating-point images.
  final radius = (4 * sigma).round();
  final kernel = Float64List(2 * radius + 1);
  var sum = 0.0;
  for (var i = -radius; i <= radius; i++) {
    kernel[i + radius] = math.exp(-(i * i) / (2 * sigma * sigma));
    sum += kernel[i + radius];
  }
  for (var i = 0; i < kernel.length; i++) {
    kernel[i] /= sum;
  }
  int reflect(int i, int n) {
    if (i < 0) return -i;
    if (i >= n) return 2 * n - 2 - i;
    return i;
  }

  final tmp = Float64List(w * h);
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      var acc = 0.0;
      for (var k = -radius; k <= radius; k++) {
        acc += src[row + reflect(x + k, w)] * kernel[k + radius];
      }
      tmp[row + x] = acc;
    }
  }
  final out = Float64List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var acc = 0.0;
      for (var k = -radius; k <= radius; k++) {
        acc += tmp[reflect(y + k, h) * w + x] * kernel[k + radius];
      }
      out[y * w + x] = acc;
    }
  }
  return out;
}

/// Stretches values to 0–255 and splits them with Otsu's threshold.
Uint8List _otsuMask(Float64List values) {
  var lo = double.infinity;
  var hi = -double.infinity;
  for (final v in values) {
    lo = math.min(lo, v);
    hi = math.max(hi, v);
  }
  final range = hi - lo;
  final levels = Uint8List(values.length);
  final histogram = Int32List(256);
  for (var i = 0; i < values.length; i++) {
    final v = range == 0 ? 0 : ((values[i] - lo) * 255 / range).round();
    levels[i] = v;
    histogram[v]++;
  }
  final total = values.length;
  var sumAll = 0.0;
  for (var i = 0; i < 256; i++) {
    sumAll += i * histogram[i];
  }
  var sumBack = 0.0;
  var weightBack = 0;
  var best = 0.0;
  var threshold = 0;
  for (var t = 0; t < 256; t++) {
    weightBack += histogram[t];
    if (weightBack == 0) continue;
    final weightFore = total - weightBack;
    if (weightFore == 0) break;
    sumBack += t * histogram[t];
    final meanBack = sumBack / weightBack;
    final meanFore = (sumAll - sumBack) / weightFore;
    final between =
        weightBack * weightFore * (meanBack - meanFore) * (meanBack - meanFore);
    if (between > best) {
      best = between;
      threshold = t;
    }
  }
  final mask = Uint8List(values.length);
  for (var i = 0; i < mask.length; i++) {
    mask[i] = levels[i] > threshold ? 1 : 0;
  }
  return mask;
}

/// Half-widths of each row of a disc-shaped brush of size [k].
List<int> _disc(int k) {
  final r = (k - 1) / 2;
  return [
    for (var dy = -r.floor(); dy <= r.floor(); dy++)
      r == 0
          ? 0
          : (r * math.sqrt(math.max(0, 1 - (dy * dy) / (r * r)))).round(),
  ];
}

/// Grows (dilates) the 1-pixels of [mask] by a disc of size [k].
Uint8List _dilate(Uint8List mask, int w, int h, int k) {
  final spans = _disc(k);
  final r = spans.length ~/ 2;
  // Prefix sums per row answer "any 1 within x±s" quickly.
  final prefix = Int32List((w + 1) * h);
  for (var y = 0; y < h; y++) {
    final base = y * (w + 1);
    for (var x = 0; x < w; x++) {
      prefix[base + x + 1] = prefix[base + x] + mask[y * w + x];
    }
  }
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      for (var dy = -r; dy <= r; dy++) {
        final yy = y + dy;
        if (yy < 0 || yy >= h) continue;
        final s = spans[dy + r];
        final x0 = math.max(0, x - s);
        final x1 = math.min(w - 1, x + s);
        final base = yy * (w + 1);
        if (prefix[base + x1 + 1] - prefix[base + x0] > 0) {
          out[y * w + x] = 1;
          break;
        }
      }
    }
  }
  return out;
}

/// Shrinks (erodes) by a disc; outside the photo counts as 1, like OpenCV.
Uint8List _erode(Uint8List mask, int w, int h, int k) {
  final inverted = Uint8List(mask.length);
  for (var i = 0; i < mask.length; i++) {
    inverted[i] = 1 - mask[i];
  }
  final grown = _dilate(inverted, w, h, k);
  for (var i = 0; i < grown.length; i++) {
    grown[i] = 1 - grown[i];
  }
  return grown;
}

void _close(Uint8List mask, int w, int h, int k) =>
    mask.setAll(0, _erode(_dilate(mask, w, h, k), w, h, k));

void _open(Uint8List mask, int w, int h, int k) =>
    mask.setAll(0, _dilate(_erode(mask, w, h, k), w, h, k));

class _Component {
  _Component(
    this.area,
    this.boundary,
    this.perimeter,
    this.outline,
    this.edgeCover,
  );
  final int area;

  /// For each side of the photo (top, right, bottom, left), the fraction
  /// of it the region touches.
  final List<double> edgeCover;
  final List<(double, double)> boundary;

  /// The outer outline's pixels, in order around the region.
  final List<(double, double)> outline;

  /// Length of the outer outline, pixel to pixel (like OpenCV's arcLength
  /// of its contour).
  final double perimeter;
}

/// The largest 8-connected region of 1-pixels, with its edge pixels.
_Component? _largestComponent(Uint8List mask, int w, int h) {
  final labels = Int32List(w * h);
  final stack = Int32List(w * h);
  var bestLabel = 0;
  var bestArea = 0;
  var label = 0;
  for (var start = 0; start < mask.length; start++) {
    if (mask[start] == 0 || labels[start] != 0) continue;
    label++;
    var area = 0;
    var top = 0;
    stack[top++] = start;
    labels[start] = label;
    while (top > 0) {
      final i = stack[--top];
      area++;
      final x = i % w;
      final y = i ~/ w;
      for (var dy = -1; dy <= 1; dy++) {
        final yy = y + dy;
        if (yy < 0 || yy >= h) continue;
        for (var dx = -1; dx <= 1; dx++) {
          final xx = x + dx;
          if (xx < 0 || xx >= w) continue;
          final j = yy * w + xx;
          if (mask[j] == 1 && labels[j] == 0) {
            labels[j] = label;
            stack[top++] = j;
          }
        }
      }
    }
    if (area > bestArea) {
      bestArea = area;
      bestLabel = label;
    }
  }
  if (bestLabel == 0) return null;
  final boundary = <(double, double)>[];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (labels[y * w + x] != bestLabel) continue;
      final edge =
          x == 0 ||
          y == 0 ||
          x == w - 1 ||
          y == h - 1 ||
          labels[y * w + x - 1] != bestLabel ||
          labels[y * w + x + 1] != bestLabel ||
          labels[(y - 1) * w + x] != bestLabel ||
          labels[(y + 1) * w + x] != bestLabel;
      if (edge) boundary.add((x.toDouble(), y.toDouble()));
    }
  }
  final (length, outline) = _traceOutline(labels, bestLabel, w, h);
  var top = 0, right = 0, bottom = 0, left = 0;
  for (var x = 0; x < w; x++) {
    if (labels[x] == bestLabel) top++;
    if (labels[(h - 1) * w + x] == bestLabel) bottom++;
  }
  for (var y = 0; y < h; y++) {
    if (labels[y * w] == bestLabel) left++;
    if (labels[y * w + w - 1] == bestLabel) right++;
  }
  return _Component(bestArea, boundary, length, outline, [
    top / w,
    right / h,
    bottom / w,
    left / h,
  ]);
}

/// Walks once around the outside of region [label] (Moore neighbour
/// tracing) and returns the distance travelled and the pixels visited.
(double, List<(double, double)>) _traceOutline(
  Int32List labels,
  int label,
  int w,
  int h,
) {
  final start = labels.indexOf(label);
  if (start < 0) return (0, const []);
  // Clockwise on screen, starting east.
  const dx = [1, 1, 0, -1, -1, -1, 0, 1];
  const dy = [0, 1, 1, 1, 0, -1, -1, -1];
  bool inside(int x, int y) =>
      x >= 0 && y >= 0 && x < w && y < h && labels[y * w + x] == label;

  int? step(int x, int y, int from) {
    for (var i = 0; i < 8; i++) {
      final d = (from + i) % 8;
      if (inside(x + dx[d], y + dy[d])) return d;
    }
    return null;
  }

  final sx = start % w;
  final sy = start ~/ w;
  // Pixels west, north-west, north and north-east of the first pixel are
  // outside the region, so the search can start looking west.
  final firstDir = step(sx, sy, 4);
  final points = <(double, double)>[(sx.toDouble(), sy.toDouble())];
  if (firstDir == null) return (0, points);
  var x = sx;
  var y = sy;
  var d = firstDir;
  var length = 0.0;
  for (var guard = 0; guard < 4 * w * h; guard++) {
    x += dx[d];
    y += dy[d];
    length += d.isOdd ? math.sqrt2 : 1;
    final next = step(x, y, (d + (d.isEven ? 7 : 6)) % 8)!;
    if (x == sx && y == sy && next == firstDir) break;
    points.add((x.toDouble(), y.toDouble()));
    d = next;
  }
  return (length, points);
}

/// Top-left, top-right, bottom-right, bottom-left.
List<(double, double)> _orderCorners(List<(double, double)> pts) {
  (double, double) pick(double Function((double, double)) key, bool max) =>
      pts.reduce((a, b) => (max ? key(a) >= key(b) : key(a) <= key(b)) ? a : b);
  return [
    pick((p) => p.$1 + p.$2, false),
    pick((p) => p.$2 - p.$1, false),
    pick((p) => p.$1 + p.$2, true),
    pick((p) => p.$2 - p.$1, true),
  ];
}

/// Fraction of points along side a–b where the inside is clearly whiter
/// than the outside. Points whose outside falls off the photo are skipped.
double _sideScore(
  Float64List white,
  int w,
  int h,
  (double, double) a,
  (double, double) b,
  (double, double) centre,
  double offset,
  double contrast,
) {
  final len = distance(a, b);
  if (len == 0) return 0;
  final t = ((b.$1 - a.$1) / len, (b.$2 - a.$2) / len);
  var n = (-t.$2, t.$1);
  final mid = ((a.$1 + b.$1) / 2, (a.$2 + b.$2) / 2);
  if ((centre.$1 - mid.$1) * n.$1 + (centre.$2 - mid.$2) * n.$2 < 0) {
    n = (-n.$1, -n.$2);
  }
  var good = 0;
  var total = 0;
  for (var i = 0; i < 40; i++) {
    final f = 0.1 + 0.8 * i / 39;
    final p = (a.$1 + (b.$1 - a.$1) * f, a.$2 + (b.$2 - a.$2) * f);
    final pin = (p.$1 + n.$1 * offset, p.$2 + n.$2 * offset);
    final pout = (p.$1 - n.$1 * offset, p.$2 - n.$2 * offset);
    if (pout.$1 < 0 || pout.$1 >= w || pout.$2 < 0 || pout.$2 >= h) continue;
    if (pin.$1 < 0 || pin.$1 >= w || pin.$2 < 0 || pin.$2 >= h) continue;
    total++;
    final inside = white[pin.$2.toInt() * w + pin.$1.toInt()];
    final outside = white[pout.$2.toInt() * w + pout.$1.toInt()];
    if (inside - outside > contrast) good++;
  }
  return total == 0 ? 0 : good / total;
}
