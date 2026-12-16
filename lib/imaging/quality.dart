import 'luma.dart';

/// Thresholds for the image-quality checks (spec §4.2).
///
/// Measured on a copy of the photo whose longest side is
/// [ImagingConfig.analysisSize] pixels. These defaults are starting points,
/// not calibrated values: run `dart run tool/calibrate.dart <folder>` on real
/// homework photos and adjust. "fail" blocks sending; "warn" only shows a
/// warning.
class QualityThresholds {
  const QualityThresholds({
    this.failBlur = 15,
    this.warnBlur = 40,
    this.failDark = 35,
    this.warnDark = 60,
    this.failBright = 245,
    this.warnBright = 230,
    this.warnContrast = 8,
  });

  /// Variance of the Laplacian; lower = blurrier.
  final double failBlur;
  final double warnBlur;

  /// Average brightness, 0–255.
  final double failDark;
  final double warnDark;
  final double failBright;
  final double warnBright;

  /// Standard deviation of brightness; lower = flatter, washed-out image.
  /// Measured on the cropped page, a clear white sheet with light writing
  /// scores only about 11–14 (calibration photos, Dec 2026), so this is
  /// set below that.
  final double warnContrast;
}

class QualityMetrics {
  const QualityMetrics({
    required this.blurScore,
    required this.brightness,
    required this.contrast,
  });

  final double blurScore;
  final double brightness;
  final double contrast;
}

enum QualityIssueKind {
  blurry,
  tooDark,
  tooBright,
  lowContrast,
  notChecked,

  /// The page runs off the edge of the photo, so part may be missing.
  touchesEdge,

  /// The page's edges can't be seen: it may be cut off, or it's on a
  /// surface as light as the paper.
  edgesHidden,
}

enum IssueSeverity { warning, fail }

class QualityIssue {
  const QualityIssue(this.kind, this.severity);

  factory QualityIssue.fromJson(Map<String, Object?> json) => QualityIssue(
    QualityIssueKind.values.byName(json['kind']! as String),
    IssueSeverity.values.byName(json['severity']! as String),
  );

  final QualityIssueKind kind;
  final IssueSeverity severity;

  bool get isFail => severity == IssueSeverity.fail;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'severity': severity.name,
  };

  /// What's wrong with page [pageNumber] and what to do about it.
  String message(int pageNumber) {
    final strong = isFail;
    switch (kind) {
      case QualityIssueKind.blurry:
        return strong
            ? 'Page $pageNumber is too blurry to read. Hold the phone steady '
                  'and retake it.'
            : 'Page $pageNumber might be blurry. Check it, or retake it.';
      case QualityIssueKind.tooDark:
        return strong
            ? 'Page $pageNumber is too dark. Turn on a light and retake it.'
            : 'Page $pageNumber is a bit dark. Check that it’s readable.';
      case QualityIssueKind.tooBright:
        return strong
            ? 'Page $pageNumber is too bright to read. Avoid glare and '
                  'retake it.'
            : 'Page $pageNumber is very bright. Check for glare.';
      case QualityIssueKind.lowContrast:
        return 'Page $pageNumber looks faded. Check that the writing is '
            'readable.';
      case QualityIssueKind.touchesEdge:
        return 'Page $pageNumber may be cut off at the edge of the photo. '
            'Check that nothing is missing, or retake it.';
      case QualityIssueKind.edgesHidden:
        return 'Page $pageNumber may be cut off, or the table is too light '
            'to see the page’s edges. Check that nothing is missing. A dark '
            'table works best.';
      case QualityIssueKind.notChecked:
        return 'Page $pageNumber couldn’t be checked automatically. Look at '
            'it to make sure it’s readable.';
    }
  }
}

/// Measures sharpness (variance of the Laplacian), brightness and contrast.
QualityMetrics measureQuality(Luma image) {
  final w = image.width;
  final h = image.height;
  var sum = 0.0;
  var sumSquares = 0.0;
  var count = 0;
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final laplacian =
          4 * image.at(x, y) -
          image.at(x - 1, y) -
          image.at(x + 1, y) -
          image.at(x, y - 1) -
          image.at(x, y + 1);
      sum += laplacian;
      sumSquares += laplacian * laplacian;
      count++;
    }
  }
  final blurScore = count == 0
      ? 0.0
      : (sumSquares / count) - (sum / count) * (sum / count);
  return QualityMetrics(
    blurScore: blurScore,
    brightness: image.mean,
    contrast: image.standardDeviation,
  );
}

List<QualityIssue> assessQuality(QualityMetrics m, QualityThresholds t) {
  return [
    if (m.blurScore < t.failBlur)
      const QualityIssue(QualityIssueKind.blurry, IssueSeverity.fail)
    else if (m.blurScore < t.warnBlur)
      const QualityIssue(QualityIssueKind.blurry, IssueSeverity.warning),
    if (m.brightness < t.failDark)
      const QualityIssue(QualityIssueKind.tooDark, IssueSeverity.fail)
    else if (m.brightness < t.warnDark)
      const QualityIssue(QualityIssueKind.tooDark, IssueSeverity.warning),
    if (m.brightness > t.failBright)
      const QualityIssue(QualityIssueKind.tooBright, IssueSeverity.fail)
    else if (m.brightness > t.warnBright)
      const QualityIssue(QualityIssueKind.tooBright, IssueSeverity.warning),
    if (m.contrast < t.warnContrast)
      const QualityIssue(QualityIssueKind.lowContrast, IssueSeverity.warning),
  ];
}
