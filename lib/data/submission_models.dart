import 'dart:convert';
import 'dart:typed_data';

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
    this.senderEmail,
    this.toRecipients = const [],
    this.ccRecipients = const [],
    this.sendAttempts = 0,
    this.lastError,
    this.rfcMessageId,
    this.sentAt,
    this.providerMessageId,
    this.updatedAt,
    this.resendCount = 0,
    this.lastSentAt,
    this.photosDeletedAt,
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
    senderEmail: row['sender_email'] as String?,
    toRecipients: row['to_recipients'] == null
        ? const []
        : _stringList(row['to_recipients']),
    ccRecipients: row['cc_recipients'] == null
        ? const []
        : _stringList(row['cc_recipients']),
    sendAttempts: (row['send_attempts'] as int?) ?? 0,
    lastError: row['last_error'] as String?,
    rfcMessageId: row['rfc_message_id'] as String?,
    sentAt: row['sent_at'] == null
        ? null
        : DateTime.parse(row['sent_at']! as String),
    providerMessageId: row['provider_message_id'] as String?,
    updatedAt: row['updated_at'] == null
        ? null
        : DateTime.parse(row['updated_at']! as String),
    resendCount: (row['resend_count'] as int?) ?? 0,
    lastSentAt: _date(row['last_sent_at']),
    photosDeletedAt: _date(row['photos_deleted_at']),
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

  // Filled in when sending starts (a snapshot, so history shows who it
  // actually went to even if settings change later).
  final String? senderEmail;
  final List<String> toRecipients;
  final List<String> ccRecipients;
  final int sendAttempts;

  /// Why the last attempt failed: a [SendFailure] name, or another short
  /// code. Never contains personal data.
  final String? lastError;
  final String? rfcMessageId;
  final DateTime? sentAt;

  /// Gmail's id for the sent message; null if it was marked sent by hand.
  final String? providerMessageId;
  final DateTime? updatedAt;

  /// Times it was sent again after the first send (filled in by queries).
  final int resendCount;

  /// The latest time Gmail accepted it, counting "Send again" (filled in
  /// by queries).
  final DateTime? lastSentAt;

  /// When its photos were deleted from the phone; null if they're kept.
  final DateTime? photosDeletedAt;

  bool get hasPhotos => pageCount > 0 && photosDeletedAt == null;
}

DateTime? _date(Object? value) =>
    value is String ? DateTime.parse(value) : null;

List<String> _stringList(Object? json) =>
    (jsonDecode(json! as String) as List).cast<String>();

/// One time Gmail accepted an assignment.
class SendRecord {
  const SendRecord({
    required this.sentAt,
    required this.isResend,
    this.providerMessageId,
    this.to = const [],
    this.cc = const [],
  });

  factory SendRecord.fromRow(Map<String, Object?> row) => SendRecord(
    sentAt: DateTime.parse(row['sent_at']! as String),
    isResend: row['is_resend'] == 1,
    providerMessageId: row['provider_message_id'] as String?,
    to: row['to_recipients'] == null
        ? const []
        : _stringList(row['to_recipients']),
    cc: row['cc_recipients'] == null
        ? const []
        : _stringList(row['cc_recipients']),
  );

  final DateTime sentAt;
  final bool isResend;
  final String? providerMessageId;
  final List<String> to;
  final List<String> cc;
}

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
    this.features,
    this.processedPath,
    this.pageFind,
    this.corners,
    this.quarterTurns = 0,
    this.useOriginal = false,
    this.croppedByHand = false,
  });

  factory SubmissionPage.fromRow(Map<String, Object?> row) {
    final blur = row['blur_score'] as double?;
    final rawFeatures = row['features'];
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
      features: rawFeatures is List<int>
          ? PageFeatures.decode(Uint8List.fromList(rawFeatures))
          : null,
      processedPath: row['processed_path'] as String?,
      pageFind: switch (row['page_find']) {
        final String name => PageFind.values.asNameMap()[name],
        _ => null,
      },
      corners: switch (row['page_corners']) {
        final String json => PageCorners.fromJson(json),
        _ => null,
      },
      quarterTurns: row['quarter_turns'] as int? ?? 0,
      useOriginal: row['use_original'] == 1,
      croppedByHand: row['cropped_by_hand'] == 1,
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
  final PageFeatures? features;

  /// Cropped/straightened/turned copy of the photo (relative path), if any.
  final String? processedPath;

  /// How sure the page finder was; null if it hasn't run.
  final PageFind? pageFind;

  /// The page's outline in the original photo, found or set by hand.
  final PageCorners? corners;

  /// Clockwise quarter turns applied to [processedPath].
  final int quarterTurns;

  /// The student chose to send the photo as taken.
  final bool useOriginal;

  /// The student set the page's corners by hand.
  final bool croppedByHand;

  /// The image shown and sent for this page.
  String get pagePath =>
      processedPath != null && !useOriginal ? processedPath! : originalPath;

  /// The cleaned-up copy is the one being used.
  bool get isProcessed => pagePath != originalPath;

  bool get hasFailedQuality => issues.any((i) => i.isFail);

  bool get hasWarnings => issues.any((i) => !i.isFail);
}
