import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import '../data/submission_models.dart';
import 'history_export.dart';

/// One assignment whose photos go into a ZIP.
class PhotoExportItem {
  const PhotoExportItem(this.submission, this.pages);

  final Submission submission;

  /// In page order.
  final List<SubmissionPage> pages;
}

class PhotoExportResult {
  const PhotoExportResult({required this.photos, required this.missing});

  /// Photos written to the ZIP.
  final int photos;

  /// Pages whose photo is no longer on the phone.
  final int missing;
}

const photoManifestColumns = [
  'Folder',
  'Class',
  'Assignment',
  'Status',
  'Date',
  'Page',
  'File',
  'Original file name',
  'Version',
];

/// Writes the photos of [items] to a ZIP at [zipPath] (spec §8.1): one
/// folder per assignment, pages named page_01.jpg, page_02.jpg… in order,
/// and manifest.csv saying which file is which page.
///
/// [absolute] turns a stored relative path into a full path. Each page's
/// image is the one that was (or will be) emailed: the cropped copy, or the
/// photo as taken if the student chose that. Photos are added without
/// recompressing; files on the phone are only read, never changed.
Future<PhotoExportResult> writePhotoZip(
  List<PhotoExportItem> items,
  String zipPath,
  String Function(String relativePath) absolute,
) async {
  final encoder = ZipFileEncoder()
    ..create(zipPath, level: ZipFileEncoder.store);
  final manifest = [photoManifestColumns.map(csvCell).join(',')];
  final usedFolders = <String>{};
  var photos = 0;
  var missing = 0;
  try {
    for (final item in items) {
      final s = item.submission;
      final folder = _uniqueName(
        safeFileName(
          '${exportDate(historyDate(s))} ${s.className} - ${s.assignmentName}',
        ),
        usedFolders,
      );
      final width = item.pages.length >= 100 ? 3 : 2;
      for (final (index, page) in item.pages.indexed) {
        final number = index + 1;
        final name = 'page_${number.toString().padLeft(width, '0')}.jpg';
        final file = File(absolute(page.pagePath));
        final exists = await file.exists();
        if (exists) {
          await encoder.addFile(file, '$folder/$name');
          photos++;
        } else {
          missing++;
        }
        manifest.add(
          [
            folder,
            s.className,
            s.assignmentName,
            statusLabel(s),
            exportDateTime(historyDate(s)),
            '$number',
            exists ? '$folder/$name' : 'Missing - no longer on this phone',
            p.basename(page.originalPath),
            page.isProcessed ? 'Cropped and straightened' : 'Photo as taken',
          ].map(csvCell).join(','),
        );
      }
    }
    encoder.addArchiveFile(
      ArchiveFile.bytes(
        'manifest.csv',
        utf8.encode('﻿${manifest.join('\r\n')}\r\n'),
      ),
    );
  } finally {
    await encoder.close();
  }
  return PhotoExportResult(photos: photos, missing: missing);
}

/// A file or folder name that is safe on phones and computers: no slashes,
/// colons or other reserved characters, no leading dots, at most 80
/// characters.
String safeFileName(String name) {
  var safe = name
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  safe = safe.replaceFirst(RegExp(r'^[.\s]+'), '');
  if (safe.length > 80) safe = safe.substring(0, 80).trimRight();
  safe = safe.replaceFirst(RegExp(r'[.\s]+$'), '');
  return safe.isEmpty ? 'assignment' : safe;
}

String _uniqueName(String name, Set<String> used) {
  var candidate = name;
  for (var n = 2; !used.add(candidate.toLowerCase()); n++) {
    candidate = '$name ($n)';
  }
  return candidate;
}
