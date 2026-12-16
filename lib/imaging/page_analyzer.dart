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

/// The result of checking the image a page will be sent as.
class PageCheck {
  const PageCheck(this.metrics, this.issues);

  final QualityMetrics metrics;
  final List<QualityIssue> issues;
}

/// Runs the quality checks, finds the points used to spot duplicates and
/// looks for the page's outline. When the page is found clearly enough to
/// crop, blur and lighting are judged on the cropped page, so a dark or
/// plain table doesn't affect them; otherwise on the whole photo.
PageAnalysis analyzeImage(img.Image photo, ImagingConfig config) =>
    _analyzeOriented(img.bakeOrientation(photo), config).$1;

(PageAnalysis, img.Image?) _analyzeOriented(
  img.Image oriented,
  ImagingConfig config,
) {
  final landscape = oriented.width >= oriented.height;
  final forFeatures = img.copyResize(
    oriented,
    width: landscape ? config.features.imageSize : null,
    height: landscape ? null : config.features.imageSize,
    interpolation: img.Interpolation.average,
  );

  final page = detectPage(oriented, config.pages);
  img.Image? cropped;
  final corners = page.corners;
  if (corners != null && page.find.canCropAutomatically) {
    try {
      cropped = warpPage(oriented, corners, config.pages);
    } on Object {
      cropped = null;
    }
  }
  final check = _checkQuality(cropped ?? oriented, config);
  return (
    PageAnalysis(
      width: oriented.width,
      height: oriented.height,
      metrics: check.metrics,
      issues: [...check.issues, ..._cutOffIssues(page, config)],
      features: extractFeatures(Luma.fromImage(forFeatures), config.features),
      pageFind: page.find,
      corners: corners,
    ),
    cropped,
  );
}

/// Blur and lighting of [image], shrunk to [ImagingConfig.analysisSize].
PageCheck _checkQuality(img.Image image, ImagingConfig config) {
  final landscape = image.width >= image.height;
  final small = img.copyResize(
    image,
    width: landscape ? config.analysisSize : null,
    height: landscape ? null : config.analysisSize,
    interpolation: img.Interpolation.average,
  );
  final metrics = measureQuality(Luma.fromImage(small));
  return PageCheck(metrics, assessQuality(metrics, config.quality));
}

List<QualityIssue> _cutOffIssues(PageDetection page, ImagingConfig config) => [
  if (page.mayBeCutOff(config.pages))
    QualityIssue(
      // With the outline found, the page clearly meets the edge; without
      // it, a light table may be hiding the page's edges.
      page.find.canCropAutomatically
          ? QualityIssueKind.touchesEdge
          : QualityIssueKind.edgesHidden,
      IssueSeverity.warning,
    ),
];

/// Reads and analyzes an image file. If the page's outline is clear, also
/// writes a cropped, straightened copy to [processedPath] (the original is
/// never changed). Throws [FormatException] if the file isn't a readable
/// image.
PageAnalysis analyzeImageFile(
  String path,
  ImagingConfig config, {
  String? processedPath,
}) {
  final (a, cropped) = _analyzeOriented(_readOriented(path), config);
  if (processedPath == null || cropped == null) return a;
  try {
    _writeJpeg(cropped, processedPath, config);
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
    corners: a.corners,
    processed: true,
  );
}

/// Checks a page again after the student changes it (spec §4.2): blur and
/// lighting of [croppedPath] if given, otherwise of the photo at
/// [photoPath]; and, if [checkCutOff], whether the page in the photo may be
/// cut off. Not checked after a crop by hand: the student placed the
/// corners. Throws [FormatException] if a file isn't a readable image.
PageCheck checkPageFiles({
  required String photoPath,
  String? croppedPath,
  required bool checkCutOff,
  required ImagingConfig config,
}) {
  final photo = croppedPath == null || checkCutOff
      ? _readOriented(photoPath)
      : null;
  final check = _checkQuality(
    croppedPath == null ? photo! : _readOriented(croppedPath),
    config,
  );
  return PageCheck(check.metrics, [
    ...check.issues,
    if (checkCutOff) ..._cutOffIssues(detectPage(photo!, config.pages), config),
  ]);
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
