import 'package:flutter_test/flutter_test.dart';
import 'package:homeworkmailer/domain/duplicates.dart';

List<RepeatWarning> warningsFor(Set<(int, int)> matches, int pageCount) =>
    repeatWarnings(
      findDuplicatePairs(
        pageIds: [for (var i = 1; i <= pageCount; i++) i * 10],
        isMatch: (a, b) => matches.contains((a ~/ 10, b ~/ 10)),
      ),
    );

void main() {
  test('one warning per later page, naming every earlier match', () {
    final w = warningsFor({(3, 6), (3, 7), (1, 7), (2, 7)}, 8);
    expect(
      [for (final x in w) x.message],
      [
        'Page 6 may be a repeat of page 3.',
        'Page 7 may be a repeat of pages 1, 2 or 3.',
      ],
    );
    expect(w.last.pairKeys, ['10-70', '20-70', '30-70']);
  });

  test('two earlier pages read naturally', () {
    final w = warningsFor({(1, 3), (2, 3)}, 3);
    expect(w.single.message, 'Page 3 may be a repeat of page 1 or page 2.');
    expect(w.single.involves(10), isTrue);
    expect(w.single.involves(30), isTrue);
    expect(w.single.involves(20), isTrue);
  });

  test('no matches, no warnings', () {
    expect(warningsFor({}, 4), isEmpty);
  });
}
