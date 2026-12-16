/// How long photos of sent assignments stay on the phone (spec §8.1).
/// Photos of assignments that failed, are waiting, or might not have been
/// sent are always kept, whatever this says.
enum PhotoKeeping {
  days30(30, '30 days'),
  days90(90, '90 days'),
  year1(365, '1 year'),
  forever(null, 'Until I delete them');

  const PhotoKeeping(this.days, this.label);

  /// The spec's default.
  static const standard = days90;

  /// Null means photos are never deleted automatically.
  final int? days;
  final String label;

  static PhotoKeeping parse(String? saved) =>
      values.asNameMap()[saved] ?? standard;

  /// Photos of assignments last sent before this are due to be deleted;
  /// null if none ever are.
  DateTime? cutoff(DateTime now) =>
      days == null ? null : now.subtract(Duration(days: days!));

  /// When photos of an assignment last sent at [lastSent] will be deleted.
  DateTime? deleteAfter(DateTime lastSent) =>
      days == null ? null : lastSent.add(Duration(days: days!));
}
