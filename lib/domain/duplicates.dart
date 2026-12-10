import '../imaging/page_analyzer.dart';

/// Two pages (by position, 0-based) that may be the same photo.
class DuplicatePair {
  const DuplicatePair({
    required this.firstIndex,
    required this.secondIndex,
    required this.firstPageId,
    required this.secondPageId,
  });

  final int firstIndex;
  final int secondIndex;
  final int firstPageId;
  final int secondPageId;

  /// Stable key for remembering that the student confirmed this pair is
  /// intentional. Based on page ids, so it survives reordering.
  String get key => pairKey(firstPageId, secondPageId);

  static String pairKey(int a, int b) => a < b ? '$a-$b' : '$b-$a';

  String get message =>
      'Pages ${firstIndex + 1} and ${secondIndex + 1} may be duplicates.';
}

/// Compares every page with every other page (spec §5.2).
/// [fingerprints] may contain nulls for pages that couldn't be analyzed.
List<DuplicatePair> findDuplicatePairs({
  required List<int> pageIds,
  required List<PageFingerprint?> fingerprints,
  required DuplicateThresholds thresholds,
}) {
  final pairs = <DuplicatePair>[];
  for (var j = 1; j < fingerprints.length; j++) {
    final b = fingerprints[j];
    if (b == null) continue;
    for (var i = 0; i < j; i++) {
      final a = fingerprints[i];
      if (a != null && a.matches(b, thresholds)) {
        pairs.add(DuplicatePair(
          firstIndex: i,
          secondIndex: j,
          firstPageId: pageIds[i],
          secondPageId: pageIds[j],
        ));
      }
    }
  }
  return pairs;
}
