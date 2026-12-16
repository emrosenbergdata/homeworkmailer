import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the phone's Share screen with [paths].
Future<void> shareWithPhone(
  List<String> paths, {
  required String subject,
  required String text,
}) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [for (final path in paths) XFile(path, mimeType: _mimeType(path))],
      subject: subject,
      text: text,
    ),
  );
}

String? _mimeType(String path) => switch (p.extension(path).toLowerCase()) {
  '.csv' => 'text/csv',
  '.pdf' => 'application/pdf',
  '.zip' => 'application/zip',
  _ => null,
};

/// The app's private export folder, emptied first. It only ever holds
/// copies made for sharing, never the student's photos themselves.
Future<Directory> appExportFolder() async {
  final cache = await getTemporaryDirectory();
  final folder = Directory(p.join(cache.path, 'exports'));
  if (await folder.exists()) await folder.delete(recursive: true);
  await folder.create(recursive: true);
  return folder;
}
