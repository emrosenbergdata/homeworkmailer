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

/// Lists every pair of pages that [isMatch] says look alike (spec §5.2).
List<DuplicatePair> findDuplicatePairs({
  required List<int> pageIds,
  required bool Function(int firstPageId, int secondPageId) isMatch,
}) => [
  for (var j = 1; j < pageIds.length; j++)
    for (var i = 0; i < j; i++)
      if (isMatch(pageIds[i], pageIds[j]))
        DuplicatePair(
          firstIndex: i,
          secondIndex: j,
          firstPageId: pageIds[i],
          secondPageId: pageIds[j],
        ),
];
