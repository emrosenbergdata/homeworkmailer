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

/// "Page 3 may be a repeat of page 1 or page 2": one warning per page,
/// listing the earlier pages it looks like (spec §5.2). The student answers
/// for the later page: take it again, or keep it as a different page.
class RepeatWarning {
  RepeatWarning({
    required this.pageIndex,
    required this.pageId,
    required List<int> earlierIndexes,
    required List<int> earlierPageIds,
  }) : earlierIndexes = List.unmodifiable(earlierIndexes),
       earlierPageIds = List.unmodifiable(earlierPageIds);

  /// The later page (0-based position) and its id.
  final int pageIndex;
  final int pageId;

  /// Earlier pages it may repeat, in page order.
  final List<int> earlierIndexes;
  final List<int> earlierPageIds;

  int get pageNumber => pageIndex + 1;

  /// Keys of the pairs this warning covers, for "keep page".
  List<String> get pairKeys => [
    for (final id in earlierPageIds) DuplicatePair.pairKey(pageId, id),
  ];

  bool involves(int pageId) =>
      this.pageId == pageId || earlierPageIds.contains(pageId);

  String get message =>
      'Page $pageNumber may be a repeat of '
      '${_pageList([for (final i in earlierIndexes) i + 1])}.';

  /// Shown on an earlier page's card.
  String get messageForEarlierPage =>
      'Page $pageNumber may be a repeat of this page.';

  static String _pageList(List<int> numbers) => switch (numbers) {
    [final only] => 'page $only',
    [final a, final b] => 'page $a or page $b',
    _ =>
      'pages ${numbers.sublist(0, numbers.length - 1).join(', ')} '
          'or ${numbers.last}',
  };
}

/// Groups unresolved pairs by their later page.
List<RepeatWarning> repeatWarnings(List<DuplicatePair> unresolved) {
  final byPage = <int, List<DuplicatePair>>{};
  for (final pair in unresolved) {
    byPage.putIfAbsent(pair.secondIndex, () => []).add(pair);
  }
  final pages = byPage.keys.toList()..sort();
  return [
    for (final index in pages)
      () {
        final pairs = byPage[index]!
          ..sort((a, b) => a.firstIndex.compareTo(b.firstIndex));
        return RepeatWarning(
          pageIndex: index,
          pageId: pairs.first.secondPageId,
          earlierIndexes: [for (final p in pairs) p.firstIndex],
          earlierPageIds: [for (final p in pairs) p.firstPageId],
        );
      }(),
  ];
}
