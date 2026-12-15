import 'dart:isolate';

import '../data/image_store.dart';
import '../email/email_provider.dart';
import '../imaging/features.dart';
import '../imaging/page_analyzer.dart';
import 'speech.dart';

/// Analyzes the photo at an absolute path.
typedef PageAnalyzer = Future<PageAnalysis> Function(String absolutePath);

/// Runs the checks on a background thread so the screen stays responsive.
PageAnalyzer backgroundAnalyzer(ImagingConfig config) =>
    (path) => Isolate.run(() => analyzeImageFile(path, config));

/// Decides, for each pair of pages, whether they show the same page.
typedef DuplicateChecker = Future<List<bool>> Function(
  List<(PageFeatures, PageFeatures)> pairs,
);

/// Compares pages on a background thread.
DuplicateChecker backgroundDuplicateChecker(DuplicateThresholds t) =>
    (pairs) => Isolate.run(() => _compareAll(pairs, t));

/// Compares pages right away, with the default thresholds (for tests).
Future<List<bool>> compareNow(List<(PageFeatures, PageFeatures)> pairs) async =>
    _compareAll(pairs, const DuplicateThresholds());

List<bool> _compareAll(
  List<(PageFeatures, PageFeatures)> pairs,
  DuplicateThresholds t,
) => [for (final (a, b) in pairs) compareFeatures(a, b, t).isDuplicate];

/// Long-lived helpers shared by the screens.
class Services {
  const Services({
    required this.images,
    required this.speaker,
    required this.analyze,
    required this.email,
    this.checkDuplicates = compareNow,
    this.imaging = const ImagingConfig(),
  });

  final ImageStore images;
  final Speaker speaker;
  final PageAnalyzer analyze;

  /// The provider used to connect the sender account and send.
  final EmailProvider email;
  final DuplicateChecker checkDuplicates;
  final ImagingConfig imaging;
}
