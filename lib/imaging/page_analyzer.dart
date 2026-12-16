import 'dart:io';

import 'package:image/image.dart' as img;

import 'features.dart';
import 'luma.dart';
import 'page_detect.dart';
import 'quality.dart';

export 'features.dart' show DuplicateThresholds, FeatureSettings, PageFeatures;
export 'page_detect.dart' show PageCorners, PageDetectSettings, PageFind;

/// All tunable image-processing settings in one place.
class ImagingConfig {
  const ImagingConfig({
    this.quality = const QualityThresholds(),
    this.duplicates = const DuplicateThresholds(),
    this.features = const FeatureSettings(),
    this.analysisSize = 512,
    this.pages = const PageDetectSettings(),
    this.jpegQuality = 90,
  });

  final QualityThresholds quality;
  final DuplicateThresholds duplicates;
  final FeatureSettings features;
  final PageDetectSettings pages;

  /// JPEG quality (0–100) of cropped and straightened pages.
  final int jpegQuality;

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
    this.pageFind = PageFind.none,
    this.corners,
    this.processed = false,
  });

  final int width;
  final int height;
  final QualityMetrics metrics;
  final List<QualityIssue> issues;

  /// Distinctive points used to spot the same page photographed twice.
  final PageFeatures features;

  /// How sure the page finder is about the page's outline.
  final PageFind pageFind;

  /// The page's outline, if one was found (also when unsure, as a starting
  /// point for cropping by hand).
  final PageCorners? corners;

  /// A cropped and straightened copy of the page was written.
  final bool processed;
}

/// Runs the quality checks, finds the points used to spot duplicates and
/// looks for the page's outline. Checks run on the whole photo, so a bad
/// crop can't hide a problem.
PageAnalysis analyzeImage(img.Image photo, ImagingConfig config) =>
    _analyzeOriented(img.bakeOrientation(photo), config);

PageAnalysis _analyzeOriented(img.Image oriented, ImagingConfig config) {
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

  final page = detectPage(oriented, config.pages);
  return PageAnalysis(
    width: oriented.width,
    height: oriented.height,
    metrics: metrics,
    issues: [
      ...assessQuality(metrics, config.quality),
      if (page.mayBeCutOff(config.pages))
        QualityIssue(
          // With the outline found, the page clearly meets the edge;
          // without it, a light table may be hiding the page's edges.
          page.find.canCropAutomatically
              ? QualityIssueKind.touchesEdge
              : QualityIssueKind.edgesHidden,
          IssueSeverity.warning,
        ),
    ],
    features: extractFeatures(Luma.fromImage(forFeatures), config.features),
    pageFind: page.find,
    corners: page.corners,
  );
}

/// Reads and analyzes an image file. If the page's outline is clear, also
/// writes a cropped, straightened copy to [processedPath] (the original is
/// never changed). Throws [FormatException] if the file isn't a readable
/// image.
PageAnalysis analyzeImageFile(
  String path,
  ImagingConfig config, {
  String? processedPath,
}) {
  final oriented = _readOriented(path);
  final a = _analyzeOriented(oriented, config);
  final corners = a.corners;
  if (processedPath == null ||
      corners == null ||
      !a.pageFind.canCropAutomatically) {
    return a;
  }
  try {
    _writeJpeg(
      warpPage(oriented, corners, config.pages),
      processedPath,
      config,
    );
  } on Object {
    // Keep the analysis; the original photo is used instead.
    return a;
  }
  return PageAnalysis(
    width: a.width,
    height: a.height,
    metrics: a.metrics,
    issues: a.issues,
    features: a.features,
    pageFind: a.pageFind,
    corners: corners,
    processed: true,
  );
}

/// Writes a copy of the photo at [path], cropped to [corners], straightened
/// and turned clockwise [quarterTurns] times, to [outPath].
void renderPageFile(
  String path,
  String outPath,
  PageCorners corners,
  int quarterTurns,
  ImagingConfig config,
) {
  var page = warpPage(_readOriented(path), corners, config.pages);
  if (quarterTurns % 4 != 0) {
    page = img.copyRotate(page, angle: 90 * (quarterTurns % 4));
  }
  _writeJpeg(page, outPath, config);
}

img.Image _readOriented(String path) {
  final photo = img.decodeImage(File(path).readAsBytesSync());
  if (photo == null) throw const FormatException('Not a readable image');
  return img.bakeOrientation(photo);
}

void _writeJpeg(img.Image image, String path, ImagingConfig config) {
  // Written under a temporary name first so a half-written file is never
  // mistaken for a finished one.
  final temp = File('$path.part');
  temp.writeAsBytesSync(img.encodeJpg(image, quality: config.jpegQuality));
  temp.renameSync(path);
}
