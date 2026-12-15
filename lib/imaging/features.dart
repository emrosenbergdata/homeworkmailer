import 'dart:math' as math;
import 'dart:typed_data';

import 'luma.dart';

/// Settings for finding distinctive points ("features") on a page photo.
class FeatureSettings {
  const FeatureSettings({
    this.imageSize = 1000,
    this.maxFeatures = 1000,
    this.cornerThreshold = 20,
    this.pyramidLevels = 4,
    this.pyramidScale = 1.3,
  });

  /// The photo is shrunk so its longest side is this many pixels first.
  final int imageSize;

  /// At most this many points are kept per photo.
  final int maxFeatures;

  /// How much brighter or darker than its surroundings a point must be to
  /// count as a corner (0–255). Lower finds more, weaker points.
  final int cornerThreshold;

  /// Points are also searched in this many smaller copies of the photo, so
  /// the same page photographed closer or further away still matches.
  final int pyramidLevels;
  final double pyramidScale;
}

/// Settings for deciding whether two photos show the same page.
class DuplicateThresholds {
  const DuplicateThresholds({
    this.maxDescriptorDistance = 64,
    this.ratio = 0.8,
    this.inlierTolerance = 0.015,
    this.minInliers = 20,
    this.minSpread = 0.2,
  });

  /// Two points can only pair up if their 256-bit descriptions differ in at
  /// most this many bits.
  final int maxDescriptorDistance;

  /// A pairing is kept only if it is clearly better than the second-best
  /// candidate (best distance < ratio × second best).
  final double ratio;

  /// How far (as a fraction of the photo's longest side) a point may land
  /// from where the page geometry predicts and still count as agreeing.
  final double inlierTolerance;

  /// At least this many paired points must agree on one page position.
  final int minInliers;

  /// The agreeing points must span at least this fraction of the photo's
  /// width and height, so a shared logo or heading alone isn't a match.
  final double minSpread;
}

/// The distinctive points found on one photo, with a 256-bit description
/// of the surroundings of each. Positions are in the shrunk image.
class PageFeatures {
  PageFeatures({
    required this.width,
    required this.height,
    required this.xs,
    required this.ys,
    required this.descriptors,
  }) : assert(descriptors.length == xs.length * _words);

  static const _words = 8; // 8 × 32 bits = 256-bit descriptors.

  /// Restores features saved with [encode].
  factory PageFeatures.decode(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final count = data.getUint32(0, Endian.little);
    var offset = 12;
    Float32List floats() {
      final list = Float32List(count);
      for (var i = 0; i < count; i++, offset += 4) {
        list[i] = data.getFloat32(offset, Endian.little);
      }
      return list;
    }

    final xs = floats();
    final ys = floats();
    final descriptors = Uint32List(count * _words);
    for (var i = 0; i < descriptors.length; i++, offset += 4) {
      descriptors[i] = data.getUint32(offset, Endian.little);
    }
    return PageFeatures(
      width: data.getUint32(4, Endian.little),
      height: data.getUint32(8, Endian.little),
      xs: xs,
      ys: ys,
      descriptors: descriptors,
    );
  }

  final int width;
  final int height;
  final Float32List xs;
  final Float32List ys;
  final Uint32List descriptors;

  int get length => xs.length;

  Uint8List encode() {
    final data = ByteData(12 + length * (8 + _words * 4))
      ..setUint32(0, length, Endian.little)
      ..setUint32(4, width, Endian.little)
      ..setUint32(8, height, Endian.little);
    var offset = 12;
    for (final list in [xs, ys]) {
      for (final v in list) {
        data.setFloat32(offset, v, Endian.little);
        offset += 4;
      }
    }
    for (final w in descriptors) {
      data.setUint32(offset, w, Endian.little);
      offset += 4;
    }
    return data.buffer.asUint8List();
  }
}

// ---------------------------------------------------------------------------
// Finding features (FAST corners + rotated BRIEF descriptions, as in ORB).
// ---------------------------------------------------------------------------

const _circle = [
  [0, -3], [1, -3], [2, -2], [3, -1], [3, 0], [3, 1], [2, 2], [1, 3], //
  [0, 3], [-1, 3], [-2, 2], [-3, 1], [-3, 0], [-3, -1], [-2, -2], [-1, -3],
];

const _patchRadius = 15;
const _border = 19; // Patch radius plus room for blurring and corner test.
const _angleBins = 32;

/// 256 point pairs within the patch, fixed so every photo is described the
/// same way. Generated once from a fixed seed.
final List<Int8List> _pattern = () {
  final random = math.Random(0x5EED);
  double gaussian() {
    // Box–Muller.
    final u = 1 - random.nextDouble();
    final v = random.nextDouble();
    return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * v);
  }

  int coordinate() {
    final c = (gaussian() * _patchRadius / 2.5).round();
    return c.clamp(-13, 13);
  }

  final pattern = Int8List(256 * 4);
  for (var i = 0; i < pattern.length; i++) {
    pattern[i] = coordinate();
  }
  // Pre-rotate the pattern for each orientation bin.
  return List.generate(_angleBins, (bin) {
    final angle = bin * 2 * math.pi / _angleBins;
    final c = math.cos(angle);
    final s = math.sin(angle);
    final rotated = Int8List(pattern.length);
    for (var i = 0; i < pattern.length; i += 2) {
      final x = pattern[i];
      final y = pattern[i + 1];
      rotated[i] = (c * x - s * y).round().clamp(-_patchRadius, _patchRadius);
      rotated[i + 1] = (s * x + c * y).round().clamp(
        -_patchRadius,
        _patchRadius,
      );
    }
    return rotated;
  });
}();

/// Finds up to [FeatureSettings.maxFeatures] distinctive points in [image]
/// (already shrunk to [FeatureSettings.imageSize]).
PageFeatures extractFeatures(Luma image, FeatureSettings settings) {
  final xs = <double>[];
  final ys = <double>[];
  final descriptors = <int>[];

  // Share the budget across levels, more for the full-size image.
  final weights = [
    for (var l = 0; l < settings.pyramidLevels; l++)
      math.pow(settings.pyramidScale, -l).toDouble(),
  ];
  final totalWeight = weights.fold<double>(0, (a, b) => a + b);

  var level = image;
  var scale = 1.0;
  for (var l = 0; l < settings.pyramidLevels; l++) {
    if (l > 0) {
      scale *= settings.pyramidScale;
      final w = (image.width / scale).round();
      final h = (image.height / scale).round();
      if (w < 4 * _border || h < 4 * _border) break;
      level = image.resize(w, h);
    }
    final budget = (settings.maxFeatures * weights[l] / totalWeight).round();
    _extractLevel(level, settings, budget, (x, y, words) {
      xs.add(x * scale);
      ys.add(y * scale);
      descriptors.addAll(words);
    });
  }

  return PageFeatures(
    width: image.width,
    height: image.height,
    xs: Float32List.fromList(xs),
    ys: Float32List.fromList(ys),
    descriptors: Uint32List.fromList(descriptors),
  );
}

void _extractLevel(
  Luma level,
  FeatureSettings settings,
  int budget,
  void Function(double x, double y, List<int> words) emit,
) {
  final w = level.width;
  final h = level.height;
  final pixels = Uint8List(w * h);
  for (var i = 0; i < pixels.length; i++) {
    pixels[i] = level.data[i].round().clamp(0, 255);
  }

  // 1. FAST-9 corners: 9 neighbours in a row on a small circle all clearly
  //    brighter or all clearly darker than the centre.
  final t = settings.cornerThreshold;
  final offsets = [for (final c in _circle) c[1] * w + c[0]];
  final scores = Int32List(w * h);
  final ring = Int32List(16);
  for (var y = _border; y < h - _border; y++) {
    for (var x = _border; x < w - _border; x++) {
      final i = y * w + x;
      final p = pixels[i];
      // Quick rejection using four compass points.
      var bright = 0;
      var dark = 0;
      for (var k = 0; k < 16; k += 4) {
        final v = pixels[i + offsets[k]];
        if (v > p + t) bright++;
        if (v < p - t) dark++;
      }
      if (bright < 2 && dark < 2) continue;
      for (var k = 0; k < 16; k++) {
        ring[k] = pixels[i + offsets[k]] - p;
      }
      if (_hasArc(ring, t)) {
        var score = 0;
        for (var k = 0; k < 16; k++) {
          final d = ring[k].abs() - t;
          if (d > 0) score += d;
        }
        scores[i] = score;
      }
    }
  }

  // 2. Keep only local maxima, then rank them by how corner-like they are
  //    (Harris response), spreading them over the image.
  final candidates = <_Candidate>[];
  for (var y = _border; y < h - _border; y++) {
    for (var x = _border; x < w - _border; x++) {
      final i = y * w + x;
      final s = scores[i];
      if (s == 0) continue;
      if (s < scores[i - 1] ||
          s <= scores[i + 1] ||
          s < scores[i - w - 1] ||
          s < scores[i - w] ||
          s < scores[i - w + 1] ||
          s <= scores[i + w - 1] ||
          s <= scores[i + w] ||
          s <= scores[i + w + 1]) {
        continue;
      }
      candidates.add(_Candidate(x, y, _harris(pixels, w, x, y)));
    }
  }
  candidates.sort((a, b) => b.response.compareTo(a.response));

  const grid = 8;
  final cellCap = math.max(1, (budget * 2 / (grid * grid)).ceil());
  final cellCounts = Int32List(grid * grid);
  final chosen = <_Candidate>[];
  final skipped = <_Candidate>[];
  for (final c in candidates) {
    if (chosen.length >= budget) break;
    final cell = (c.y * grid ~/ h) * grid + (c.x * grid ~/ w);
    if (cellCounts[cell] < cellCap) {
      cellCounts[cell]++;
      chosen.add(c);
    } else {
      skipped.add(c);
    }
  }
  for (final c in skipped) {
    if (chosen.length >= budget) break;
    chosen.add(c);
  }

  // 3. Describe each point: orientation from the patch's brightness
  //    centroid, then 256 brightness comparisons in a rotated pattern on a
  //    slightly blurred copy (less sensitive to noise).
  final smooth = _boxBlur(_boxBlur(pixels, w, h), w, h);
  for (final c in chosen) {
    var m01 = 0.0;
    var m10 = 0.0;
    for (var dy = -_patchRadius; dy <= _patchRadius; dy++) {
      final span = math.sqrt(_patchRadius * _patchRadius - dy * dy).floor();
      final row = (c.y + dy) * w + c.x;
      for (var dx = -span; dx <= span; dx++) {
        final v = smooth[row + dx];
        m10 += dx * v;
        m01 += dy * v;
      }
    }
    var angle = math.atan2(m01, m10);
    if (angle < 0) angle += 2 * math.pi;
    final bin = (angle * _angleBins / (2 * math.pi)).round() % _angleBins;
    final pattern = _pattern[bin];
    final centre = c.y * w + c.x;
    final words = List<int>.filled(PageFeatures._words, 0);
    for (var b = 0; b < 256; b++) {
      final j = b * 4;
      final a = smooth[centre + pattern[j + 1] * w + pattern[j]];
      final d = smooth[centre + pattern[j + 3] * w + pattern[j + 2]];
      if (a < d) words[b >> 5] |= 1 << (b & 31);
    }
    emit(c.x.toDouble(), c.y.toDouble(), words);
  }
}

bool _hasArc(Int32List ring, int t) {
  var brightRun = 0;
  var darkRun = 0;
  for (var k = 0; k < 16 + 8; k++) {
    final d = ring[k & 15];
    brightRun = d > t ? brightRun + 1 : 0;
    darkRun = d < -t ? darkRun + 1 : 0;
    if (brightRun >= 9 || darkRun >= 9) return true;
  }
  return false;
}

double _harris(Uint8List pixels, int w, int x, int y) {
  var xx = 0.0;
  var yy = 0.0;
  var xy = 0.0;
  for (var dy = -3; dy <= 3; dy++) {
    for (var dx = -3; dx <= 3; dx++) {
      final i = (y + dy) * w + x + dx;
      final gx =
          (pixels[i - w + 1] + 2 * pixels[i + 1] + pixels[i + w + 1]) -
          (pixels[i - w - 1] + 2 * pixels[i - 1] + pixels[i + w - 1]);
      final gy =
          (pixels[i + w - 1] + 2 * pixels[i + w] + pixels[i + w + 1]) -
          (pixels[i - w - 1] + 2 * pixels[i - w] + pixels[i - w + 1]);
      xx += (gx * gx).toDouble();
      yy += (gy * gy).toDouble();
      xy += (gx * gy).toDouble();
    }
  }
  return xx * yy - xy * xy - 0.04 * (xx + yy) * (xx + yy);
}

Uint8List _boxBlur(Uint8List src, int w, int h) {
  final tmp = Uint16List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 1; x < w - 1; x++) {
      final i = y * w + x;
      tmp[i] = src[i - 1] + src[i] + src[i + 1];
    }
  }
  final out = Uint8List.fromList(src);
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final i = y * w + x;
      out[i] = (tmp[i - w] + tmp[i] + tmp[i + w]) ~/ 9;
    }
  }
  return out;
}

class _Candidate {
  _Candidate(this.x, this.y, this.response);
  final int x;
  final int y;
  final double response;
}

// ---------------------------------------------------------------------------
// Comparing two photos.
// ---------------------------------------------------------------------------

/// How well two photos agree, and whether that's enough to call them the
/// same page.
class FeatureMatch {
  const FeatureMatch({
    required this.pairs,
    required this.inliers,
    required this.spread,
    required this.isDuplicate,
  });

  /// Points that found a likely partner in the other photo.
  final int pairs;

  /// Of those, how many agree on one consistent position of the page
  /// (allowing for rotation, tilt and distance).
  final int inliers;

  /// How much of the photo the agreeing points cover (0–1, the smaller of
  /// width and height coverage, in both photos).
  final double spread;

  final bool isDuplicate;
}

/// Checks whether [a] and [b] are photos of the same page: pairs up similar
/// points, then looks for one perspective transform (the page moved,
/// rotated, tilted or zoomed) that most pairs agree with.
FeatureMatch compareFeatures(
  PageFeatures a,
  PageFeatures b,
  DuplicateThresholds t,
) {
  const none = FeatureMatch(
    pairs: 0,
    inliers: 0,
    spread: 0,
    isDuplicate: false,
  );
  if (a.length < 4 || b.length < 4) return none;

  // 1. Pair each point in A with its most similar point in B.
  final ax = <double>[];
  final ay = <double>[];
  final bx = <double>[];
  final by = <double>[];
  final sa = 1 / math.max(a.width, a.height);
  final sb = 1 / math.max(b.width, b.height);
  const words = PageFeatures._words;
  for (var i = 0; i < a.length; i++) {
    var best = 1 << 30;
    var second = 1 << 30;
    var bestJ = -1;
    final ai = i * words;
    for (var j = 0; j < b.length; j++) {
      final bj = j * words;
      var d = 0;
      for (var k = 0; k < words && d < second; k++) {
        d += _popCount(a.descriptors[ai + k] ^ b.descriptors[bj + k]);
      }
      if (d < best) {
        second = best;
        best = d;
        bestJ = j;
      } else if (d < second) {
        second = d;
      }
    }
    if (best <= t.maxDescriptorDistance && best < t.ratio * second) {
      ax.add(a.xs[i] * sa);
      ay.add(a.ys[i] * sa);
      bx.add(b.xs[bestJ] * sb);
      by.add(b.ys[bestJ] * sb);
    }
  }
  final n = ax.length;
  if (n < 4) {
    return FeatureMatch(pairs: n, inliers: 0, spread: 0, isDuplicate: false);
  }

  // 2. RANSAC: try transforms through 4 random pairs, keep the one most
  //    pairs agree with. Fixed seed so results are repeatable.
  final random = math.Random(1);
  final tol2 = t.inlierTolerance * t.inlierTolerance;
  var bestInliers = <int>[];
  for (var iter = 0; iter < 1500; iter++) {
    final pick = <int>{};
    while (pick.length < 4) {
      pick.add(random.nextInt(n));
    }
    final idx = pick.toList();
    final hm = _homography(
      [for (final k in idx) ax[k]],
      [for (final k in idx) ay[k]],
      [for (final k in idx) bx[k]],
      [for (final k in idx) by[k]],
    );
    if (hm == null) continue;
    final inliers = <int>[];
    for (var k = 0; k < n; k++) {
      final w = hm[6] * ax[k] + hm[7] * ay[k] + 1;
      if (w <= 0) continue;
      final px = (hm[0] * ax[k] + hm[1] * ay[k] + hm[2]) / w;
      final py = (hm[3] * ax[k] + hm[4] * ay[k] + hm[5]) / w;
      final dx = px - bx[k];
      final dy = py - by[k];
      if (dx * dx + dy * dy <= tol2) inliers.add(k);
    }
    if (inliers.length > bestInliers.length) {
      bestInliers = inliers;
      if (inliers.length > 0.9 * n) break;
    }
  }

  double coverage(List<double> xs, List<double> ys, PageFeatures f, double s) {
    if (bestInliers.isEmpty) return 0;
    var minX = double.infinity, maxX = -double.infinity;
    var minY = double.infinity, maxY = -double.infinity;
    for (final k in bestInliers) {
      minX = math.min(minX, xs[k]);
      maxX = math.max(maxX, xs[k]);
      minY = math.min(minY, ys[k]);
      maxY = math.max(maxY, ys[k]);
    }
    return math.min(
      (maxX - minX) / (f.width * s),
      (maxY - minY) / (f.height * s),
    );
  }

  final spread = math.min(coverage(ax, ay, a, sa), coverage(bx, by, b, sb));
  return FeatureMatch(
    pairs: n,
    inliers: bestInliers.length,
    spread: spread,
    isDuplicate: bestInliers.length >= t.minInliers && spread >= t.minSpread,
  );
}

int _popCount(int x) {
  x = x - ((x >> 1) & 0x55555555);
  x = (x & 0x33333333) + ((x >> 2) & 0x33333333);
  x = (x + (x >> 4)) & 0x0F0F0F0F;
  return ((x * 0x01010101) & 0xFFFFFFFF) >> 24;
}

/// Perspective transform mapping 4 points (x, y) to (u, v), as
/// [h0..h7] with h8 = 1; null if the points are degenerate.
Float64List? _homography(
  List<double> x,
  List<double> y,
  List<double> u,
  List<double> v,
) {
  // 8 equations, 8 unknowns; Gaussian elimination with partial pivoting.
  final m = List.generate(8, (_) => Float64List(9));
  for (var i = 0; i < 4; i++) {
    m[2 * i].setAll(0, [
      x[i],
      y[i],
      1,
      0,
      0,
      0,
      -u[i] * x[i],
      -u[i] * y[i],
      u[i],
    ]);
    m[2 * i + 1].setAll(0, [
      0,
      0,
      0,
      x[i],
      y[i],
      1,
      -v[i] * x[i],
      -v[i] * y[i],
      v[i],
    ]);
  }
  for (var col = 0; col < 8; col++) {
    var pivot = col;
    for (var r = col + 1; r < 8; r++) {
      if (m[r][col].abs() > m[pivot][col].abs()) pivot = r;
    }
    if (m[pivot][col].abs() < 1e-9) return null;
    final tmp = m[col];
    m[col] = m[pivot];
    m[pivot] = tmp;
    for (var r = 0; r < 8; r++) {
      if (r == col) continue;
      final f = m[r][col] / m[col][col];
      if (f == 0) continue;
      for (var c = col; c < 9; c++) {
        m[r][c] -= f * m[col][c];
      }
    }
  }
  return Float64List.fromList([for (var r = 0; r < 8; r++) m[r][8] / m[r][r]]);
}
