import 'dart:isolate';

import '../data/image_store.dart';
import '../imaging/page_analyzer.dart';
import 'speech.dart';

/// Analyzes the photo at an absolute path.
typedef PageAnalyzer = Future<PageAnalysis> Function(String absolutePath);

/// Runs the checks on a background thread so the screen stays responsive.
PageAnalyzer backgroundAnalyzer(ImagingConfig config) =>
    (path) => Isolate.run(() => analyzeImageFile(path, config));

/// Long-lived helpers shared by the screens.
class Services {
  const Services({
    required this.images,
    required this.speaker,
    required this.analyze,
    this.imaging = const ImagingConfig(),
  });

  final ImageStore images;
  final Speaker speaker;
  final PageAnalyzer analyze;
  final ImagingConfig imaging;
}
