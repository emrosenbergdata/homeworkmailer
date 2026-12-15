import '../../email/email_provider.dart';

/// What to tell the student after a failed send. [code] is a
/// [SendFailure] name or another code stored in the submission.
String sendFailureMessage(String? code) {
  final failure = SendFailure.values.where((f) => f.name == code).firstOrNull;
  return switch (failure) {
    SendFailure.offline =>
      'No internet connection, so nothing was sent. Your assignment is '
          'saved. Tap “Retry Sending” when you’re online.',
    SendFailure.needsReconnect =>
      'Gmail permission has expired or was removed. Reconnect in Settings → '
          'Student Email Account, then tap “Retry Sending”.',
    SendFailure.rejected =>
      'Gmail refused the email. Check the teacher and CC addresses, then '
          'try again.',
    SendFailure.tooLarge =>
      'The photos are too large to email together (Gmail allows about '
          '25 MB). Retake the largest pages or split the assignment.',
    SendFailure.rateLimited =>
      'Gmail says too many emails were sent recently. Wait a few minutes, '
          'then tap “Retry Sending”.',
    SendFailure.serverError =>
      'Gmail had a temporary problem, so nothing was sent. Tap “Retry '
          'Sending” in a few minutes.',
    SendFailure.ambiguous => uncertainSendMessage,
    null => switch (code) {
      'interrupted' => uncertainSendMessage,
      'photoUnreadable' =>
        'A photo couldn’t be read, so nothing was sent. Retake the page and '
            'try again.',
      _ => 'Sending didn’t work. Your assignment is saved; please try again.',
    },
  };
}

const uncertainSendMessage =
    'The connection was lost while sending, so HomeworkMailer can’t tell '
    'whether Gmail sent it. Open the Gmail app and look in “Sent” before '
    'sending again.';

const sentMessage =
    'Email sent successfully. Gmail accepted the message for sending.';
