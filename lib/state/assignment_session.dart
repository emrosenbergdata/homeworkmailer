import 'package:flutter/foundation.dart';

import '../data/image_store.dart';
import '../data/submission_models.dart';
import '../data/submission_repository.dart';
import '../domain/duplicates.dart';
import '../imaging/page_analyzer.dart';
import '../services/services.dart';

/// Result of adding or retaking a photo, used to warn the student right away.
class CaptureResult {
  const CaptureResult({required this.page, required this.newDuplicates});

  final SubmissionPage page;

  /// Duplicate pairs involving the new photo.
  final List<DuplicatePair> newDuplicates;
}

/// One assignment being photographed and reviewed. Every change is saved
/// immediately, so nothing is lost if the app closes.
class AssignmentSession extends ChangeNotifier {
  AssignmentSession._(
    this._repo,
    this._images,
    this._analyze,
    this._checkDuplicates,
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
  String imagePath(SubmissionPage page) => _images.absolute(page.originalPath);

  List<DuplicatePair> get duplicatePairs => findDuplicatePairs(
    pageIds: [for (final p in _pages) p.id],
    isMatch: (a, b) => _matches[DuplicatePair.pairKey(a, b)] ?? false,
  );

  List<DuplicatePair> get unresolvedDuplicates => duplicatePairs
      .where((d) => !_submission.confirmedDuplicates.contains(d.key))
      .toList();

  /// Adds a new photo at the end.
  Future<CaptureResult> addCapture(String tempPath) =>
      _withProcessing(() async {
        final relative = await _images.importCapture(_submission.id, tempPath);
        final id = await _repo.addPage(
          _submission.id,
          relative,
          await _tryAnalyze(relative),
        );
        return _resultFor(id);
      });

  /// Replaces [old] with a retaken photo in the same position.
  Future<CaptureResult> replacePage(SubmissionPage old, String tempPath) =>
      _withProcessing(() async {
        final relative = await _images.importCapture(_submission.id, tempPath);
        final id = await _repo.replacePage(
          old,
          relative,
          await _tryAnalyze(relative),
        );
        await _images.deleteImage(old.originalPath);
        return _resultFor(id);
      });

  Future<void> deletePage(SubmissionPage page) async {
    await _repo.deletePage(page);
    await _images.deleteImage(page.originalPath);
    await _reload();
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

  /// The student says these two pages are intentionally alike.
  Future<void> keepBoth(DuplicatePair pair) async {
    await _repo.setConfirmedDuplicates(_submission.id, {
      ..._submission.confirmedDuplicates,
      pair.key,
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

  Future<PageAnalysis?> _tryAnalyze(String relativePath) async {
    try {
      return await _analyze(_images.absolute(relativePath));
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
      newDuplicates: unresolvedDuplicates
          .where((d) => d.firstPageId == pageId || d.secondPageId == pageId)
          .toList(),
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
