import 'dart:io';
import 'dart:isolate';

import '../data/image_store.dart';
import '../email/email_provider.dart';
import '../imaging/features.dart';
import '../imaging/page_analyzer.dart';
import 'mail_domain.dart';
import 'speech.dart';
import 'storage_space.dart';

/// Analyzes the photo at an absolute path and, if the page's outline is
/// clear, writes a cropped, straightened copy to [processedPath].
typedef PageAnalyzer = Future<PageAnalysis> Function(
  String absolutePath,
  String processedPath,
);

/// Runs the checks on a background thread so the screen stays responsive.
PageAnalyzer backgroundAnalyzer(ImagingConfig config) =>
    (path, processedPath) => Isolate.run(
      () => analyzeImageFile(path, config, processedPath: processedPath),
    );

/// Writes a copy of the photo at [absolutePath] cropped to [corners],
/// straightened and turned clockwise [quarterTurns] times.
typedef PageRenderer = Future<void> Function(
  String absolutePath,
  String outPath,
  PageCorners corners,
  int quarterTurns,
);

/// Renders pages on a background thread.
PageRenderer backgroundRenderer(ImagingConfig config) =>
    (path, outPath, corners, turns) => Isolate.run(
      () => renderPageFile(path, outPath, corners, turns, config),
    );

/// Renders right away, with the default settings (for tests).
Future<void> renderNow(
  String path,
  String outPath,
  PageCorners corners,
  int quarterTurns,
) async =>
    renderPageFile(path, outPath, corners, quarterTurns, const ImagingConfig());

/// Checks a page again after the student changes it (see [checkPageFiles];
/// paths are absolute).
typedef PageChecker = Future<PageCheck> Function({
  required String photoPath,
  String? croppedPath,
  required bool checkCutOff,
});

/// Checks pages on a background thread.
PageChecker backgroundChecker(ImagingConfig config) =>
    ({required photoPath, croppedPath, required checkCutOff}) => Isolate.run(
      () => checkPageFiles(
        photoPath: photoPath,
        croppedPath: croppedPath,
        checkCutOff: checkCutOff,
        config: config,
      ),
    );

/// Checks right away, with the default settings (for tests).
Future<PageCheck> checkNow({
  required String photoPath,
  String? croppedPath,
  required bool checkCutOff,
}) async => checkPageFiles(
  photoPath: photoPath,
  croppedPath: croppedPath,
  checkCutOff: checkCutOff,
  config: const ImagingConfig(),
);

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

/// Hands finished export files to the phone's Share screen, where the
/// student picks where they go (Files, Drive, email…).
typedef FileSharer = Future<void> Function(
  List<String> paths, {
  required String subject,
  required String text,
});

/// An empty folder to write export files to before sharing them.
typedef ExportFolder = Future<Directory> Function();

/// Shares nothing (for tests).
Future<void> shareNowhere(
  List<String> paths, {
  required String subject,
  required String text,
}) async {}

/// A new temporary folder (for tests).
Future<Directory> tempExportFolder() =>
    Directory.systemTemp.createTemp('exports');

/// Long-lived helpers shared by the screens.
class Services {
  const Services({
    required this.images,
    required this.speaker,
    required this.analyze,
    required this.email,
    this.checkDuplicates = compareNow,
    this.render = renderNow,
    this.check = checkNow,
    this.imaging = const ImagingConfig(),
    this.share = shareNowhere,
    this.exportFolder = tempExportFolder,
    this.storageSpace = unknownStorageSpace,
    this.checkDomain = uncheckedDomain,
  });

  final ImageStore images;
  final Speaker speaker;
  final PageAnalyzer analyze;

  /// The provider used to connect the sender account and send.
  final EmailProvider email;
  final DuplicateChecker checkDuplicates;

  /// Re-crops or turns a page after the student edits it.
  final PageRenderer render;

  /// Checks a page again after a crop or a switch to the photo as taken.
  final PageChecker check;
  final ImagingConfig imaging;
  final FileSharer share;
  final ExportFolder exportFolder;
  final StorageSpaceReader storageSpace;

  /// Whether an email domain can receive email.
  final MailDomainChecker checkDomain;
}
