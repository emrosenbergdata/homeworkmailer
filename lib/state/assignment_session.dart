import 'package:flutter/foundation.dart';

import '../data/image_store.dart';
import '../data/submission_models.dart';
import '../data/submission_repository.dart';
import '../domain/duplicates.dart';
import '../imaging/page_analyzer.dart';
import '../imaging/quality.dart';
import '../services/services.dart';

/// Result of adding or retaking a photo, used to warn the student right away.
class CaptureResult {
  const CaptureResult({required this.page, required this.newRepeats});

  final SubmissionPage page;

  /// Repeat warnings involving the new photo.
  final List<RepeatWarning> newRepeats;
}

/// One assignment being photographed and reviewed. Every change is saved
/// immediately, so nothing is lost if the app closes.
class AssignmentSession extends ChangeNotifier {
  AssignmentSession._(
    this._repo,
    this._images,
    this._analyze,
    this._checkDuplicates,
    this._render,
    this._check,
    this._submission,
    this._pages,
  );

  static Future<AssignmentSession> open(
    int submissionId, {
    required SubmissionRepository repository,
    required Services services,
  }) async {
    final submission = await repository.get(submissionId);
    if (submission == null) throw StateError('Assignment not found');
    final session = AssignmentSession._(
      repository,
      services.images,
      services.analyze,
      services.checkDuplicates,
      services.render,
      services.check,
      submission,
      await repository.pages(submissionId),
    );
    await session._compareNewPairs();
    return session;
  }

  final SubmissionRepository _repo;
  final ImageStore _images;
  final PageAnalyzer _analyze;
  final DuplicateChecker _checkDuplicates;
  final PageRenderer _render;
  final PageChecker _check;

  /// Comparison results by [DuplicatePair.pairKey]. Page ids never change
  /// (a retake gets a new id), so results stay valid.
  final Map<String, bool> _matches = {};

  Submission _submission;
  List<SubmissionPage> _pages;
  int _processing = 0;

  Submission get submission => _submission;
  List<SubmissionPage> get pages => _pages;
  int get expectedPages => _submission.expectedPages;
  bool get isProcessing => _processing > 0;

  /// The image to show (and send) for [page]: the cleaned-up copy unless
  /// the student chose the photo as taken.
  String imagePath(SubmissionPage page) => _images.absolute(page.pagePath);

  /// The photo as taken, for cropping by hand.
  String originalImagePath(SubmissionPage page) =>
      _images.absolute(page.originalPath);

  List<DuplicatePair> get duplicatePairs => findDuplicatePairs(
    pageIds: [for (final p in _pages) p.id],
    isMatch: (a, b) => _matches[DuplicatePair.pairKey(a, b)] ?? false,
  );

  List<DuplicatePair> get unresolvedDuplicates => duplicatePairs
      .where((d) => !_submission.confirmedDuplicates.contains(d.key))
      .toList();

  /// One warning per page that may repeat earlier pages.
  List<RepeatWarning> get repeats => repeatWarnings(unresolvedDuplicates);

  /// Adds a new photo at the end.
  Future<CaptureResult> addCapture(String tempPath) =>
      _withProcessing(() async {
        final relative = await _images.importCapture(_submission.id, tempPath);
        final processed = _images.newDerivedPath(relative);
        final id = await _repo.addPage(
          _submission.id,
          relative,
          await _tryAnalyze(relative, processed),
          processedPath: processed,
        );
        return _resultFor(id);
      });

  /// Replaces [old] with a retaken photo in the same position.
  Future<CaptureResult> replacePage(SubmissionPage old, String tempPath) =>
      _withProcessing(() async {
        final relative = await _images.importCapture(_submission.id, tempPath);
        final processed = _images.newDerivedPath(relative);
        final id = await _repo.replacePage(
          old,
          relative,
          await _tryAnalyze(relative, processed),
          processedPath: processed,
        );
        await _deletePageImages(old);
        return _resultFor(id);
      });

  Future<void> deletePage(SubmissionPage page) async {
    await _repo.deletePage(page);
    await _deletePageImages(page);
    await _reload();
  }

  /// Sends the photo as taken ([useOriginal] true) or the cleaned-up copy.
  /// Returns warnings that are new for the image now used.
  Future<List<QualityIssue>> setUseOriginal(
    SubmissionPage page,
    bool useOriginal,
  ) async {
    await _repo.updatePageImage(
      page,
      processedPath: page.processedPath,
      corners: page.corners,
      quarterTurns: page.quarterTurns,
      useOriginal: useOriginal,
    );
    final added = await _recheck(page.id);
    await _reload();
    return added;
  }

  /// Turns the page a quarter turn clockwise.
  Future<void> rotate(SubmissionPage page) => page.isProcessed
      ? _rerender(page, page.corners ?? PageCorners.full, page.quarterTurns + 1)
      : _rerender(page, PageCorners.full, 1);

  /// Crops the page to [corners] (in the original photo) and straightens it.
  /// Returns warnings that are new for the cropped page.
  Future<List<QualityIssue>> crop(
    SubmissionPage page,
    PageCorners corners,
  ) async {
    await _rerender(
      page,
      corners,
      page.isProcessed ? page.quarterTurns : 0,
      croppedByHand: true,
    );
    return _withProcessing(() async {
      final added = await _recheck(page.id);
      await _reload();
      return added;
    });
  }

  /// Checks the image [pageId] is now sent as and saves its warnings. Turning
  /// alone doesn't change them, so it isn't rechecked. If the check fails, the
  /// earlier warnings stay.
  Future<List<QualityIssue>> _recheck(int pageId) async {
    final page = (await _repo.pages(_submission.id))
        .where((p) => p.id == pageId)
        .firstOrNull;
    if (page == null) return const [];
    try {
      final check = await _check(
        photoPath: _images.absolute(page.originalPath),
        croppedPath: page.isProcessed ? _images.absolute(page.pagePath) : null,
        checkCutOff: !(page.isProcessed && page.croppedByHand),
      );
      return await _repo.updatePageQuality(page, check);
    } on Object {
      return const [];
    }
  }

  Future<void> _rerender(
    SubmissionPage page,
    PageCorners corners,
    int quarterTurns, {
    bool? croppedByHand,
  }) => _withProcessing(() async {
    final out = _images.newDerivedPath(page.originalPath);
    try {
      await _render(
        _images.absolute(page.originalPath),
        _images.absolute(out),
        corners,
        quarterTurns % 4,
      );
    } on Object {
      await _images.deleteImage(out);
      rethrow;
    }
    await _repo.updatePageImage(
      page,
      processedPath: out,
      corners: corners,
      quarterTurns: quarterTurns % 4,
      useOriginal: false,
      croppedByHand: croppedByHand,
    );
    // Only the previous derived copy; the original is never deleted here.
    final previous = page.processedPath;
    if (previous != null) await _images.deleteImage(previous);
    await _reload();
  });

  Future<void> _deletePageImages(SubmissionPage page) async {
    await _images.deleteImage(page.originalPath);
    final processed = page.processedPath;
    if (processed != null) await _images.deleteImage(processed);
  }

  /// Moves the page at [from] to position [to] (0-based).
  Future<void> movePage(int from, int to) async {
    final ids = [for (final p in _pages) p.id];
    ids.insert(to, ids.removeAt(from));
    await _repo.setPageOrder(_submission.id, ids);
    await _reload();
  }

  /// Re-reads the assignment, e.g. after sending changed its status.
  Future<void> refresh() => _reload();

  /// The student corrects the number of pages the assignment has.
  Future<void> setExpectedPages(int count) async {
    await _repo.setExpectedPages(_submission.id, count);
    await _reload();
  }

  /// Moves the assignment to another class (the wrong one was picked).
  /// Who it's sent to follows the class.
  Future<void> changeClass({
    required int classId,
    required String className,
  }) async {
    await _repo.setClass(
      _submission.id,
      classId: classId,
      className: className,
    );
    await _reload();
  }

  /// Renames the assignment.
  Future<void> rename(String assignmentName) async {
    await _repo.rename(_submission.id, assignmentName);
    await _reload();
  }

  /// The student says the warned page is a different page, not a repeat
  /// of any of the pages it was flagged with.
  Future<void> keepPage(RepeatWarning warning) async {
    await _repo.setConfirmedDuplicates(_submission.id, {
      ..._submission.confirmedDuplicates,
      ...warning.pairKeys,
    });
    await _reload();
  }

  /// The student checked a page's warnings and says it's readable.
  Future<void> acknowledgeQuality(SubmissionPage page) async {
    await _repo.acknowledgeQuality(page.id);
    await _reload();
  }

  /// Deletes this unsent assignment and its photos.
  Future<void> discard() async {
    await _repo.delete(_submission.id);
    await _images.deleteSubmissionImages(_submission.id);
  }

  Future<PageAnalysis?> _tryAnalyze(
    String relativePath,
    String processedPath,
  ) async {
    try {
      return await _analyze(
        _images.absolute(relativePath),
        _images.absolute(processedPath),
      );
    } on Object {
      // Spec §12: keep the photo and let the student check it by eye.
      return null;
    }
  }

  Future<CaptureResult> _resultFor(int pageId) async {
    await _reload();
    final page = _pages.firstWhere((p) => p.id == pageId);
    return CaptureResult(
      page: page,
      newRepeats: repeats.where((w) => w.involves(pageId)).toList(),
    );
  }

  Future<T> _withProcessing<T>(Future<T> Function() work) async {
    _processing++;
    notifyListeners();
    try {
      return await work();
    } finally {
      _processing--;
      notifyListeners();
    }
  }

  Future<void> _reload() async {
    _submission = (await _repo.get(_submission.id))!;
    _pages = await _repo.pages(_submission.id);
    await _compareNewPairs();
    notifyListeners();
  }

  /// Compares every pair of pages not compared yet. Pages that couldn't be
  /// analyzed are skipped.
  Future<void> _compareNewPairs() async {
    final keys = <String>[];
    final pairs = <(PageFeatures, PageFeatures)>[];
    for (var j = 1; j < _pages.length; j++) {
      final b = _pages[j].features;
      if (b == null) continue;
      for (var i = 0; i < j; i++) {
        final a = _pages[i].features;
        final key = DuplicatePair.pairKey(_pages[i].id, _pages[j].id);
        if (a == null || _matches.containsKey(key)) continue;
        keys.add(key);
        pairs.add((a, b));
      }
    }
    if (pairs.isEmpty) return;
    final results = await _checkDuplicates(pairs);
    for (var k = 0; k < keys.length; k++) {
      _matches[keys[k]] = results[k];
    }
  }
}
