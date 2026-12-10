import 'dart:math' as math;
import 'dart:typed_data';

import 'luma.dart';

/// A compact "fingerprint" of an image. Similar-looking images have hashes
/// that differ in only a few bits (a small [distance]).
class ImageHash {
  ImageHash(this.bytes, this.bitLength);

  factory ImageHash.fromBits(List<bool> bits) {
    final bytes = Uint8List((bits.length + 7) ~/ 8);
    for (var i = 0; i < bits.length; i++) {
      if (bits[i]) bytes[i >> 3] |= 1 << (7 - (i & 7));
    }
    return ImageHash(bytes, bits.length);
  }

  factory ImageHash.fromHex(String hex) {
    final bytes = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return ImageHash(bytes, bytes.length * 8);
  }

  final Uint8List bytes;
  final int bitLength;

  String toHex() =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  /// Number of differing bits (Hamming distance).
  int distance(ImageHash other) {
    assert(other.bytes.length == bytes.length);
    var count = 0;
    for (var i = 0; i < bytes.length; i++) {
      var x = bytes[i] ^ other.bytes[i];
      while (x != 0) {
        x &= x - 1;
        count++;
      }
    }
    return count;
  }
}

final List<Float64List> _dctCos = List.generate(
  8,
  (u) => Float64List.fromList(
    List.generate(32, (x) => math.cos((2 * x + 1) * u * math.pi / 64)),
  ),
);

/// 64-bit perceptual hash (pHash): shrink to 32×32, take the lowest 8×8
/// frequencies of a discrete cosine transform, and record which are above
/// the median. Tolerates resizing, lighting changes and small shifts.
ImageHash perceptualHash(Luma image) {
  final s = image.resize(32, 32);
  final coefficients = Float64List(64);
  for (var u = 0; u < 8; u++) {
    final cu = _dctCos[u];
    for (var v = 0; v < 8; v++) {
      final cv = _dctCos[v];
      var sum = 0.0;
      for (var y = 0; y < 32; y++) {
        var row = 0.0;
        for (var x = 0; x < 32; x++) {
          row += s.data[y * 32 + x] * cv[x];
        }
        sum += row * cu[y];
      }
      coefficients[u * 8 + v] = sum;
    }
  }
  // Median of all but the first (overall brightness) coefficient.
  final sorted = coefficients.sublist(1)..sort();
  final median = sorted[sorted.length ~/ 2];
  return ImageHash.fromBits([for (final c in coefficients) c > median]);
}

/// 256-bit difference hash (dHash): shrink to 17×16 and record whether each
/// pixel is darker than its right-hand neighbour. Captures finer layout
/// detail than pHash, so the two together give fewer false matches.
ImageHash differenceHash(Luma image) {
  const size = 16;
  final s = image.resize(size + 1, size);
  return ImageHash.fromBits([
    for (var y = 0; y < size; y++)
      for (var x = 0; x < size; x++) s.at(x, y) < s.at(x + 1, y),
  ]);
}
