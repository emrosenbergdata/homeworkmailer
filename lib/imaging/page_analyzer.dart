import 'dart:io';

import 'package:image/image.dart' as img;

import 'hashing.dart';
import 'luma.dart';
import 'quality.dart';

/// Thresholds for duplicate detection (spec §5.2). Starting points, not
/// calibrated values; see [QualityThresholds] for how to calibrate.
class DuplicateThresholds {
  const DuplicateThresholds({
    this.maxPHashDistance = 10,
    this.maxDHashDistance = 50,
  });

  /// Out of 64 bits.
  final int maxPHashDistance;

  /// Out of 256 bits.
  final int maxDHashDistance;
}

/// All tunable image-processing settings in one place.
class ImagingConfig {
  const ImagingConfig({
    this.quality = const QualityThresholds(),
    this.duplicates = const DuplicateThresholds(),
    this.analysisSize = 512,
    this.hashCropFraction = 0.8,
  });

  final QualityThresholds quality;
  final DuplicateThresholds duplicates;

  /// Photos are shrunk so their longest side is this many pixels before
  /// checking. Changing it changes what the blur numbers mean.
  final int analysisSize;

  /// Duplicate hashes use only the middle part of the photo, so the table
  /// or background around the page matters less.
  final double hashCropFraction;
}

/// Hashes of a page photographed at each of the four 90° rotations, so a
/// page photographed sideways or upside down still matches itself.
class PageFingerprint {
  const PageFingerprint({required this.pHashes, required this.dHashes});

  factory PageFingerprint.decode(String pHashes, String dHashes) =>
      PageFingerprint(
        pHashes: pHashes.split(',').map(ImageHash.fromHex).toList(),
        dHashes: dHashes.split(',').map(ImageHash.fromHex).toList(),
      );

  /// Index = clockwise quarter turns.
  final List<ImageHash> pHashes;
  final List<ImageHash> dHashes;

  String encodePHashes() => pHashes.map((h) => h.toHex()).join(',');
  String encodeDHashes() => dHashes.map((h) => h.toHex()).join(',');

  /// True if this page looks like [other] at any rotation.
  bool matches(PageFingerprint other, DuplicateThresholds t) {
    for (var turns = 0; turns < 4; turns++) {
      if (pHashes[0].distance(other.pHashes[turns]) <= t.maxPHashDistance &&
          dHashes[0].distance(other.dHashes[turns]) <= t.maxDHashDistance) {
        return true;
      }
    }
    return false;
  }
}

class PageAnalysis {
  const PageAnalysis({
    required this.width,
    required this.height,
    required this.metrics,
    required this.issues,
    required this.fingerprint,
  });

  final int width;
  final int height;
  final QualityMetrics metrics;
  final List<QualityIssue> issues;
  final PageFingerprint fingerprint;
}

/// Runs the quality checks and computes duplicate fingerprints for a photo.
PageAnalysis analyzeImage(img.Image photo, ImagingConfig config) {
  final oriented = img.bakeOrientation(photo);
  final landscape = oriented.width >= oriented.height;
  final small = img.copyResize(
    oriented,
    width: landscape ? config.analysisSize : null,
    height: landscape ? null : config.analysisSize,
    interpolation: img.Interpolation.average,
  );
  final luma = Luma.fromImage(small);
  final metrics = measureQuality(luma);

  final cropped = luma.centerCrop(config.hashCropFraction);
  final rotations = [for (var t = 0; t < 4; t++) cropped.rotate(t)];

  return PageAnalysis(
    width: oriented.width,
    height: oriented.height,
    metrics: metrics,
    issues: assessQuality(metrics, config.quality),
    fingerprint: PageFingerprint(
      pHashes: rotations.map(perceptualHash).toList(),
      dHashes: rotations.map(differenceHash).toList(),
    ),
  );
}

/// Reads and analyzes an image file. Throws [FormatException] if the file
/// isn't a readable image.
PageAnalysis analyzeImageFile(String path, ImagingConfig config) {
  final photo = img.decodeImage(File(path).readAsBytesSync());
  if (photo == null) throw const FormatException('Not a readable image');
  return analyzeImage(photo, config);
}
