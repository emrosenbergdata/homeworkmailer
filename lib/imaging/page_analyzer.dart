import 'dart:io';

import 'package:image/image.dart' as img;

import 'features.dart';
import 'luma.dart';
import 'quality.dart';

export 'features.dart' show DuplicateThresholds, FeatureSettings, PageFeatures;

/// All tunable image-processing settings in one place.
class ImagingConfig {
  const ImagingConfig({
    this.quality = const QualityThresholds(),
    this.duplicates = const DuplicateThresholds(),
    this.features = const FeatureSettings(),
    this.analysisSize = 512,
  });

  final QualityThresholds quality;
  final DuplicateThresholds duplicates;
  final FeatureSettings features;

  /// Photos are shrunk so their longest side is this many pixels before
  /// checking. Changing it changes what the blur numbers mean.
  final int analysisSize;
}

class PageAnalysis {
  const PageAnalysis({
    required this.width,
    required this.height,
    required this.metrics,
    required this.issues,
    required this.features,
  });

  final int width;
  final int height;
  final QualityMetrics metrics;
  final List<QualityIssue> issues;

  /// Distinctive points used to spot the same page photographed twice.
  final PageFeatures features;
}

/// Runs the quality checks and finds the points used to spot duplicates.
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

  final forFeatures = img.copyResize(
    oriented,
    width: landscape ? config.features.imageSize : null,
    height: landscape ? null : config.features.imageSize,
    interpolation: img.Interpolation.average,
  );

  return PageAnalysis(
    width: oriented.width,
    height: oriented.height,
    metrics: metrics,
    issues: assessQuality(metrics, config.quality),
    features: extractFeatures(Luma.fromImage(forFeatures), config.features),
  );
}

/// Reads and analyzes an image file. Throws [FormatException] if the file
/// isn't a readable image.
PageAnalysis analyzeImageFile(String path, ImagingConfig config) {
  final photo = img.decodeImage(File(path).readAsBytesSync());
  if (photo == null) throw const FormatException('Not a readable image');
  return analyzeImage(photo, config);
}
