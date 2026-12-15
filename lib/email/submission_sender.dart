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
  const SendResult(this.status, {this.failure, this.alreadyHandled = false});

  /// The submission's status afterwards.
  final SubmissionStatus status;

  /// Why it wasn't sent (null when sent).
  final SendFailure? failure;

  /// Nothing was done because a send was already running or finished.
  final bool alreadyHandled;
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

    final mime = email.toMime();
    for (var attempt = 0; ; attempt++) {
      try {
        final providerId = await _provider.send(account, mime);
        await _repo.markSent(id, providerMessageId: providerId);
        return const SendResult(SubmissionStatus.sent);
      } on EmailSendException catch (e) {
        final failure = e.failure;
        final retry =
            failure.retryable &&
            failure != SendFailure.offline &&
            attempt < retryDelays.length;
        if (retry) {
          await _wait(retryDelays[attempt]);
          continue;
        }
        if (failure == SendFailure.ambiguous) {
          await _repo.markNeedsAttention(id, failure.name);
          return SendResult(SubmissionStatus.needsAttention, failure: failure);
        }
        await _repo.markFailed(id, failure.name);
        return SendResult(SubmissionStatus.failed, failure: failure);
      } on Object {
        // Unexpected error inside the app before or during the request:
        // treat the outcome as unknown rather than risk a duplicate.
        await _repo.markNeedsAttention(id, SendFailure.ambiguous.name);
        return const SendResult(
          SubmissionStatus.needsAttention,
          failure: SendFailure.ambiguous,
        );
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
    EmailRecipients recipients,
  ) async {
    final pages = await _repo.pages(submission.id);
    final student = profile.fullName;
    return OutgoingEmail(
      from: account.email,
      fromName: student,
      to: recipients.to,
      cc: recipients.cc,
      subject: emailSubject(
        className: submission.className,
        assignmentName: submission.assignmentName,
        studentName: student,
      ),
      body: emailBody(
        className: submission.className,
        assignmentName: submission.assignmentName,
        studentName: student,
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
            bytes: await File(_images.absolute(page.originalPath))
                .readAsBytes(),
          ),
      ],
      messageId: submission.rfcMessageId!,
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
