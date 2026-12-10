import 'dart:convert';

import '../imaging/page_analyzer.dart';
import '../imaging/quality.dart';

enum SubmissionStatus { draft, ready, sending, sent, failed, needsAttention }

/// One assignment being prepared or sent.
class Submission {
  const Submission({
    required this.id,
    required this.classId,
    required this.className,
    required this.assignmentName,
    required this.expectedPages,
    required this.status,
    required this.extraCc,
    required this.removedCc,
    required this.confirmedDuplicates,
    required this.createdAt,
    this.pageCount = 0,
  });

  factory Submission.fromRow(Map<String, Object?> row) => Submission(
        id: row['id']! as int,
        classId: row['class_id'] as int?,
        className: row['class_name']! as String,
        assignmentName: row['assignment_name']! as String,
        expectedPages: row['expected_pages']! as int,
        status: SubmissionStatus.values.byName(row['status']! as String),
        extraCc: _stringList(row['extra_cc']),
        removedCc: _stringList(row['removed_cc']),
        confirmedDuplicates: _stringList(row['confirmed_duplicates']).toSet(),
        createdAt: DateTime.parse(row['created_at']! as String),
        pageCount: (row['page_count'] as int?) ?? 0,
      );

  final int id;

  /// Null if the class has since been deleted.
  final int? classId;
  final String className;
  final String assignmentName;
  final int expectedPages;
  final SubmissionStatus status;

  /// CC addresses added for this assignment only.
  final List<String> extraCc;

  /// Default CC addresses (normalized) left off this assignment only.
  final List<String> removedCc;

  /// Duplicate-pair keys the student said are intentional.
  final Set<String> confirmedDuplicates;
  final DateTime createdAt;

  /// Number of photographed pages (filled in by list queries).
  final int pageCount;
}

List<String> _stringList(Object? json) =>
    (jsonDecode(json! as String) as List).cast<String>();

/// One photographed page.
class SubmissionPage {
  const SubmissionPage({
    required this.id,
    required this.submissionId,
    required this.pageNumber,
    required this.originalPath,
    required this.issues,
    required this.qualityAcknowledged,
    this.width,
    this.height,
    this.metrics,
    this.fingerprint,
  });

  factory SubmissionPage.fromRow(Map<String, Object?> row) {
    final blur = row['blur_score'] as double?;
    final phash = row['phash'] as String?;
    final dhash = row['dhash'] as String?;
    return SubmissionPage(
      id: row['id']! as int,
      submissionId: row['submission_id']! as int,
      pageNumber: row['page_number']! as int,
      originalPath: row['original_path']! as String,
      width: row['width'] as int?,
      height: row['height'] as int?,
      metrics: blur == null
          ? null
          : QualityMetrics(
              blurScore: blur,
              brightness: row['brightness']! as double,
              contrast: row['contrast']! as double,
            ),
      issues: [
        for (final item in jsonDecode(row['quality_issues']! as String) as List)
          QualityIssue.fromJson((item as Map).cast<String, Object?>()),
      ],
      qualityAcknowledged: row['quality_acknowledged'] == 1,
      fingerprint: (phash == null || dhash == null)
          ? null
          : PageFingerprint.decode(phash, dhash),
    );
  }

  final int id;
  final int submissionId;

  /// 1-based position in the assignment.
  final int pageNumber;

  /// Path of the original photo, relative to the app's private image folder.
  final String originalPath;
  final int? width;
  final int? height;
  final QualityMetrics? metrics;
  final List<QualityIssue> issues;

  /// The student looked at the (soft) warnings and said the page is fine.
  final bool qualityAcknowledged;

  /// Null if the photo couldn't be analyzed.
  final PageFingerprint? fingerprint;

  bool get hasFailedQuality => issues.any((i) => i.isFail);

  bool get hasWarnings => issues.any((i) => !i.isFail);
}
