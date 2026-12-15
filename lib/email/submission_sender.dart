import 'dart:io';
import 'dart:math';

import '../data/image_store.dart';
import '../data/models.dart';
import '../data/submission_models.dart';
import '../data/submission_repository.dart';
import '../domain/email_composition.dart';
import '../domain/recipients.dart';
import 'email_message.dart';
import 'email_provider.dart';

/// What happened when the student tapped Submit.
class SendResult {
  const SendResult(
    this.status, {
    this.failure,
    this.alreadyHandled = false,
    this.photosMissing = false,
  });

  /// The submission's status afterwards.
  final SubmissionStatus status;

  /// Why it wasn't sent (null when sent).
  final SendFailure? failure;

  /// Nothing was done because a send was already running or finished.
  final bool alreadyHandled;

  /// A resend couldn't find the photos (e.g. they were deleted).
  final bool photosMissing;
}

/// Sends one assignment through the student's provider (spec §7).
///
/// Preventing duplicate emails:
/// - The status moves to "sending" in one guarded database update before
///   anything is sent; a second tap finds it already sending and stops.
/// - Only failures where the email certainly wasn't sent (no internet,
///   Gmail refused or had a temporary error) are retried, at most twice,
///   with a short wait.
/// - If the connection breaks after the email was handed over, or the app
///   closes mid-send, the outcome is unknown: the status becomes "Needs
///   attention" and the student is asked to check Gmail's Sent folder
///   before choosing to send again. Nothing is resent automatically.
/// Photos are never deleted here.
class SubmissionSender {
  SubmissionSender({
    required SubmissionRepository repository,
    required this._images,
    required this._provider,
    this.maxAttachmentBytes = 24 * 1024 * 1024,
    this.retryDelays = const [Duration(seconds: 3), Duration(seconds: 10)],
    Future<void> Function(Duration)? wait,
  }) : _repo = repository,
       _wait = wait ?? Future<void>.delayed;

  final SubmissionRepository _repo;
  final ImageStore _images;
  final EmailProvider _provider;
  final Future<void> Function(Duration) _wait;

  /// Gmail allows 25 MB of attachments; a little is kept in reserve.
  final int maxAttachmentBytes;

  /// Waits before automatic retries; its length is the retry limit.
  final List<Duration> retryDelays;

  Future<SendResult> send({
    required Submission submission,
    required EmailAccount account,
    required StudentProfile profile,
    required EmailRecipients recipients,
    bool afterUncertainResult = false,
  }) async {
    final id = submission.id;
    final started = await _repo.beginSending(
      id,
      senderEmail: account.email,
      to: recipients.to,
      cc: recipients.cc,
      rfcMessageId: submission.rfcMessageId ?? _newMessageId(),
      afterUncertainResult: afterUncertainResult,
    );
    final current = (await _repo.get(id))!;
    if (!started) {
      return SendResult(current.status, alreadyHandled: true);
    }

    final OutgoingEmail email;
    try {
      email = await _compose(current, account, profile, recipients);
    } on Object {
      // Couldn't read a photo; nothing was sent.
      await _repo.markFailed(id, 'photoUnreadable');
      return const SendResult(SubmissionStatus.failed);
    }
    if (email.attachmentBytes > maxAttachmentBytes) {
      await _repo.markFailed(id, SendFailure.tooLarge.name);
      return const SendResult(
        SubmissionStatus.failed,
        failure: SendFailure.tooLarge,
      );
    }

    final (providerId, failure) = await _deliver(account, email.toMime());
    if (failure == null) {
      try {
        await _repo.markSent(id, providerMessageId: providerId);
      } on Object {
        // Sent, but recording it failed; don't let it look unsent.
        await _repo.markNeedsAttention(id, SendFailure.ambiguous.name);
        return const SendResult(
          SubmissionStatus.needsAttention,
          failure: SendFailure.ambiguous,
        );
      }
      return const SendResult(SubmissionStatus.sent);
    }
    if (failure == SendFailure.ambiguous) {
      await _repo.markNeedsAttention(id, failure.name);
      return SendResult(SubmissionStatus.needsAttention, failure: failure);
    }
    await _repo.markFailed(id, failure.name);
    return SendResult(SubmissionStatus.failed, failure: failure);
  }

  /// Sends an already-sent assignment again, e.g. because the teacher lost
  /// it. Goes to the same To/CC as the first send, with "Resent:" in the
  /// subject and a note in the body. The assignment stays "sent" whatever
  /// happens; a failure is only reported.
  Future<SendResult> resend({
    required Submission submission,
    required EmailAccount account,
    required StudentProfile profile,
    required DateTime firstSentAt,
  }) async {
    final id = submission.id;
    if (!await _repo.beginResend(id)) {
      return SendResult(submission.status, alreadyHandled: true);
    }
    try {
      final OutgoingEmail email;
      try {
        email = await _compose(
          submission,
          account,
          profile,
          EmailRecipients(
            to: submission.toRecipients,
            cc: submission.ccRecipients,
          ),
          messageId: _newMessageId(),
          firstSentAt: firstSentAt,
        );
      } on Object {
        return const SendResult(
          SubmissionStatus.sent,
          failure: SendFailure.rejected,
          photosMissing: true,
        );
      }
      if (email.attachmentBytes > maxAttachmentBytes) {
        return const SendResult(
          SubmissionStatus.sent,
          failure: SendFailure.tooLarge,
        );
      }
      final (providerId, failure) = await _deliver(account, email.toMime());
      if (failure == null) {
        await _repo.recordResend(
          id,
          providerMessageId: providerId,
          to: email.to,
          cc: email.cc,
        );
      }
      return SendResult(SubmissionStatus.sent, failure: failure);
    } finally {
      await _repo.endResend(id);
    }
  }

  /// Hands the message to the provider, retrying only failures where it
  /// certainly wasn't sent. Returns the provider id, or why it failed.
  Future<(String?, SendFailure?)> _deliver(
    EmailAccount account,
    List<int> mime,
  ) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return (await _provider.send(account, mime), null);
      } on EmailSendException catch (e) {
        final failure = e.failure;
        final retry =
            failure.retryable &&
            failure != SendFailure.offline &&
            attempt < retryDelays.length;
        if (!retry) return (null, failure);
        await _wait(retryDelays[attempt]);
      } on Object {
        // Unexpected error during the request: the outcome is unknown, so
        // don't risk a duplicate.
        return (null, SendFailure.ambiguous);
      }
    }
  }

  /// The student checked Gmail's Sent folder and the email is there.
  Future<void> confirmSentByStudent(int submissionId) =>
      _repo.markSent(submissionId);

  Future<OutgoingEmail> _compose(
    Submission submission,
    EmailAccount account,
    StudentProfile profile,
    EmailRecipients recipients, {
    String? messageId,
    DateTime? firstSentAt,
  }) async {
    final pages = await _repo.pages(submission.id);
    if (pages.isEmpty) throw StateError('No pages');
    final student = profile.fullName;
    final subject = emailSubject(
      className: submission.className,
      assignmentName: submission.assignmentName,
      studentName: student,
    );
    return OutgoingEmail(
      from: account.email,
      fromName: student,
      to: recipients.to,
      cc: recipients.cc,
      subject: firstSentAt == null ? subject : 'Resent: $subject',
      body: emailBody(
        className: submission.className,
        assignmentName: submission.assignmentName,
        studentName: student,
        firstSentOn: firstSentAt,
      ),
      attachments: [
        for (final page in pages)
          EmailAttachment(
            filename: attachmentFilename(
              className: submission.className,
              assignmentName: submission.assignmentName,
              pageNumber: page.pageNumber,
              pageCount: pages.length,
            ),
            // The cleaned-up copy unless the student chose the original.
            bytes: await File(_images.absolute(page.pagePath)).readAsBytes(),
          ),
      ],
      messageId: messageId ?? submission.rfcMessageId!,
      date: DateTime.now(),
    );
  }

  static String _newMessageId() {
    final random = Random.secure();
    final id = List.generate(
      20,
      (_) => random.nextInt(36).toRadixString(36),
    ).join();
    return '$id@homeworkmailer.app';
  }
}
