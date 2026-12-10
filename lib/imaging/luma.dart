import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// A grayscale (brightness-only) image with values from 0 (black) to 255
/// (white). Small, pure-Dart operations used by the quality and duplicate
/// checks, so they behave identically in the app, tests and tools.
class Luma {
  Luma(this.width, this.height, this.data)
      : assert(data.length == width * height);

  /// Builds an image from a function, mainly for tests.
  factory Luma.generate(
    int width,
    int height,
    double Function(int x, int y) valueAt,
  ) {
    final data = Float64List(width * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        data[y * width + x] = valueAt(x, y);
      }
    }
    return Luma(width, height, data);
  }

  factory Luma.fromImage(img.Image image) {
    final width = image.width;
    final data = Float64List(width * image.height);
    final scale = 255 / image.maxChannelValue;
    for (final p in image) {
      data[p.y * width + p.x] =
          (0.299 * p.r + 0.587 * p.g + 0.114 * p.b) * scale;
    }
    return Luma(width, image.height, data);
  }

  final int width;
  final int height;
  final Float64List data;

  double at(int x, int y) => data[y * width + x];

  double get mean {
    var sum = 0.0;
    for (final v in data) {
      sum += v;
    }
    return sum / data.length;
  }

  double get standardDeviation {
    final m = mean;
    var sum = 0.0;
    for (final v in data) {
      sum += (v - m) * (v - m);
    }
    return math.sqrt(sum / data.length);
  }

  /// Resizes by averaging each block of source pixels (or repeating pixels
  /// when enlarging).
  Luma resize(int newWidth, int newHeight) {
    final out = Float64List(newWidth * newHeight);
    for (var ty = 0; ty < newHeight; ty++) {
      final y0 = ty * height ~/ newHeight;
      final y1 = math.max(y0 + 1, (ty + 1) * height ~/ newHeight);
      for (var tx = 0; tx < newWidth; tx++) {
        final x0 = tx * width ~/ newWidth;
        final x1 = math.max(x0 + 1, (tx + 1) * width ~/ newWidth);
        var sum = 0.0;
        for (var y = y0; y < y1; y++) {
          final row = y * width;
          for (var x = x0; x < x1; x++) {
            sum += data[row + x];
          }
        }
        out[ty * newWidth + tx] = sum / ((x1 - x0) * (y1 - y0));
      }
    }
    return Luma(newWidth, newHeight, out);
  }

  Luma crop(int left, int top, int cropWidth, int cropHeight) {
    final out = Float64List(cropWidth * cropHeight);
    for (var y = 0; y < cropHeight; y++) {
      for (var x = 0; x < cropWidth; x++) {
        out[y * cropWidth + x] = at(left + x, top + y);
      }
    }
    return Luma(cropWidth, cropHeight, out);
  }

  /// Keeps the middle [fraction] of the image in each direction.
  Luma centerCrop(double fraction) {
    final w = math.max(1, (width * fraction).round());
    final h = math.max(1, (height * fraction).round());
    return crop((width - w) ~/ 2, (height - h) ~/ 2, w, h);
  }

  /// Rotates clockwise by [quarterTurns] × 90°.
  Luma rotate(int quarterTurns) {
    var result = this;
    for (var i = 0; i < quarterTurns % 4; i++) {
      result = result._rotate90();
    }
    return result;
  }

  Luma _rotate90() {
    final newWidth = height;
    final out = Float64List(width * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        out[x * newWidth + (height - 1 - y)] = at(x, y);
      }
    }
    return Luma(newWidth, width, out);
  }
}
