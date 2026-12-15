import 'dart:math' as math;
import 'dart:typed_data';

/// Small geometry helpers shared by the duplicate check and page cleanup.

/// Perspective transform mapping 4 points (x, y) to (u, v), as
/// [h0..h7] with h8 = 1; null if the points are degenerate.
Float64List? solveHomography(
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

/// Maps (x, y) through homography [h] (h8 = 1). Returns null if the point
/// lands at infinity or behind the camera.
(double, double)? applyHomography(Float64List h, double x, double y) {
  final w = h[6] * x + h[7] * y + 1;
  if (w.abs() < 1e-12) return null;
  return ((h[0] * x + h[1] * y + h[2]) / w, (h[3] * x + h[4] * y + h[5]) / w);
}

/// Convex hull (Andrew's monotone chain), counter-clockwise in screen
/// coordinates' maths orientation, without repeating the first point.
List<(double, double)> convexHull(List<(double, double)> points) {
  final pts = points.toSet().toList()
    ..sort(
      (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
    );
  if (pts.length < 3) return pts;
  double cross((double, double) o, (double, double) a, (double, double) b) =>
      (a.$1 - o.$1) * (b.$2 - o.$2) - (a.$2 - o.$2) * (b.$1 - o.$1);
  final lower = <(double, double)>[];
  for (final p in pts) {
    while (lower.length >= 2 &&
        cross(lower[lower.length - 2], lower.last, p) <= 0) {
      lower.removeLast();
    }
    lower.add(p);
  }
  final upper = <(double, double)>[];
  for (final p in pts.reversed) {
    while (upper.length >= 2 &&
        cross(upper[upper.length - 2], upper.last, p) <= 0) {
      upper.removeLast();
    }
    upper.add(p);
  }
  return [...lower..removeLast(), ...upper..removeLast()];
}

double polygonArea(List<(double, double)> poly) {
  var sum = 0.0;
  for (var i = 0; i < poly.length; i++) {
    final a = poly[i];
    final b = poly[(i + 1) % poly.length];
    sum += a.$1 * b.$2 - b.$1 * a.$2;
  }
  return sum.abs() / 2;
}

double polygonPerimeter(List<(double, double)> poly) {
  var sum = 0.0;
  for (var i = 0; i < poly.length; i++) {
    sum += distance(poly[i], poly[(i + 1) % poly.length]);
  }
  return sum;
}

double distance((double, double) a, (double, double) b) =>
    math.sqrt(math.pow(a.$1 - b.$1, 2) + math.pow(a.$2 - b.$2, 2));

/// Simplifies a closed polygon (Douglas–Peucker): drops points closer than
/// [epsilon] to the simplified outline.
List<(double, double)> simplifyClosed(
  List<(double, double)> poly,
  double epsilon,
) {
  if (poly.length <= 3) return poly;
  // Like OpenCV: split at two points about as far apart as possible, found
  // by hopping to the farthest point three times, then simplify each half.
  int farthestFrom(int i) {
    var far = i;
    var farDist = -1.0;
    for (var j = 0; j < poly.length; j++) {
      final d = distance(poly[i], poly[j]);
      if (d > farDist) {
        farDist = d;
        far = j;
      }
    }
    return far;
  }

  var a = farthestFrom(0);
  var b = farthestFrom(a);
  a = farthestFrom(b);
  b = farthestFrom(a);
  if (a == b) return [poly[a]];
  final rotated = [...poly.sublist(a), ...poly.sublist(0, a)];
  final split = (b - a) % poly.length;
  final first = _simplifyOpen(rotated.sublist(0, split + 1), epsilon);
  final second = _simplifyOpen([
    ...rotated.sublist(split),
    rotated[0],
  ], epsilon);
  return [...first..removeLast(), ...second..removeLast()];
}

List<(double, double)> _simplifyOpen(
  List<(double, double)> pts,
  double epsilon,
) {
  if (pts.length <= 2) return pts;
  final a = pts.first;
  final b = pts.last;
  var index = -1;
  var maxDist = 0.0;
  for (var i = 1; i < pts.length - 1; i++) {
    final d = _pointLineDistance(pts[i], a, b);
    if (d > maxDist) {
      maxDist = d;
      index = i;
    }
  }
  if (maxDist <= epsilon) return [a, b];
  final left = _simplifyOpen(pts.sublist(0, index + 1), epsilon);
  final right = _simplifyOpen(pts.sublist(index), epsilon);
  return [...left..removeLast(), ...right];
}

double _pointLineDistance(
  (double, double) p,
  (double, double) a,
  (double, double) b,
) {
  final len = distance(a, b);
  if (len == 0) return distance(p, a);
  return ((b.$1 - a.$1) * (a.$2 - p.$2) - (a.$1 - p.$1) * (b.$2 - a.$2)).abs() /
      len;
}

/// Interior angle at [q] between [p] and [r], in degrees.
double angleAt((double, double) p, (double, double) q, (double, double) r) {
  final v1 = (p.$1 - q.$1, p.$2 - q.$2);
  final v2 = (r.$1 - q.$1, r.$2 - q.$2);
  final dot = v1.$1 * v2.$1 + v1.$2 * v2.$2;
  final len =
      math.sqrt(v1.$1 * v1.$1 + v1.$2 * v1.$2) *
      math.sqrt(v2.$1 * v2.$1 + v2.$2 * v2.$2);
  if (len == 0) return 0;
  return math.acos((dot / len).clamp(-1.0, 1.0)) * 180 / math.pi;
}
