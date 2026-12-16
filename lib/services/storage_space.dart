import 'package:flutter/services.dart';

/// Free and total space on the phone's storage.
class StorageSpace {
  const StorageSpace({required this.free, required this.total});

  /// Space is "low" at or below this share of the total. Configurable here
  /// rather than spread through the screens.
  static const lowFraction = 0.2;

  final int free;
  final int total;

  bool get isLow => total > 0 && free <= total * lowFraction;
}

/// Reads the phone's storage space; null if it can't be told.
typedef StorageSpaceReader = Future<StorageSpace?> Function();

const _channel = MethodChannel('homeworkmailer/storage');

/// Asks the phone. Android only for now; elsewhere returns null.
Future<StorageSpace?> readStorageSpace() async {
  try {
    final map = await _channel.invokeMapMethod<String, Object?>('space');
    final free = map?['free'];
    final total = map?['total'];
    if (free is! int || total is! int || total <= 0) return null;
    return StorageSpace(free: free, total: total);
  } on Object {
    return null;
  }
}

/// Space unknown (for tests).
Future<StorageSpace?> unknownStorageSpace() async => null;

const lowStorageAdvice =
    'We recommend deleting some homework photos or other files on your phone '
    'to free up space and help keep your phone running smoothly.';
