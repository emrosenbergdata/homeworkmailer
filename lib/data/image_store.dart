import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Stores assignment photos in the app's private folder (spec §8.1): not the
/// photo gallery, and not visible to other apps. The database stores paths
/// relative to [root], never absolute paths.
class ImageStore {
  ImageStore(this.root);

  static Future<ImageStore> open() async {
    final docs = await getApplicationDocumentsDirectory();
    return ImageStore(Directory(p.join(docs.path, 'assignments')));
  }

  final Directory root;

  /// Moves a freshly taken photo into the submission's folder and returns
  /// its relative path. Original photos are never edited afterwards.
  Future<String> importCapture(int submissionId, String sourcePath) async {
    final folder = Directory(p.join(root.path, '$submissionId'));
    await folder.create(recursive: true);
    final name = 'page_${DateTime.now().microsecondsSinceEpoch}.jpg';
    await File(sourcePath).copy(p.join(folder.path, name));
    try {
      await File(sourcePath).delete();
    } on FileSystemException {
      // The camera's temporary file; harmless if it can't be removed.
    }
    return p.join('$submissionId', name);
  }

  /// A new, unused relative path for a cropped or turned copy of
  /// [originalPath], next to it. Each edit gets a fresh name so a stale
  /// copy is never shown from the screen's image cache.
  String newDerivedPath(String originalPath) => p.join(
    p.dirname(originalPath),
    '${p.basenameWithoutExtension(originalPath)}'
    '_edit_${DateTime.now().microsecondsSinceEpoch}.jpg',
  );

  /// Where [relativePath] goes when its assignment's pages are copied to
  /// assignment [submissionId].
  String pathInSubmission(String relativePath, int submissionId) =>
      p.join('$submissionId', p.basename(relativePath));

  /// Copies the files [relativePaths] into assignment [submissionId]'s
  /// folder (see [pathInSubmission]). The originals are only read.
  Future<void> copyInto(
    int submissionId,
    Iterable<String> relativePaths,
  ) async {
    final folder = Directory(absolute('$submissionId'));
    await folder.create(recursive: true);
    for (final path in relativePaths) {
      await File(absolute(path))
          .copy(absolute(pathInSubmission(path, submissionId)));
    }
  }

  /// Full path for a stored relative path. Rejects paths that would point
  /// outside the private folder.
  String absolute(String relativePath) {
    final full = p.normalize(p.join(root.path, relativePath));
    if (!p.isWithin(root.path, full)) {
      throw ArgumentError.value(relativePath, 'relativePath', 'Invalid path');
    }
    return full;
  }

  Future<void> deleteImage(String relativePath) async {
    final file = File(absolute(relativePath));
    if (await file.exists()) await file.delete();
  }

  /// Bytes used by one assignment's photos.
  Future<int> submissionBytes(int submissionId) async {
    final folder = Directory(absolute('$submissionId'));
    if (!await folder.exists()) return 0;
    var total = 0;
    await for (final entity in folder.list(recursive: true)) {
      if (entity is File) total += await entity.length();
    }
    return total;
  }

  /// Bytes used by all stored photos.
  Future<int> usedBytes() async {
    if (!await root.exists()) return 0;
    var total = 0;
    await for (final entity in root.list(recursive: true)) {
      if (entity is File) total += await entity.length();
    }
    return total;
  }

  Future<void> deleteSubmissionImages(int submissionId) async {
    final folder = Directory(absolute('$submissionId'));
    if (await folder.exists()) await folder.delete(recursive: true);
  }
}
