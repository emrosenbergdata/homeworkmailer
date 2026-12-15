/// Email providers the app can send through. Each one is a separate adapter
/// behind [EmailProvider] (spec §2.2); only Gmail exists so far.
enum EmailProviderType {
  gmail('Gmail');

  const EmailProviderType(this.label);

  final String label;
}

/// The student's connected sender account. Holds no password or token:
/// the provider's own secure system on the phone keeps those.
class EmailAccount {
  const EmailAccount({
    required this.provider,
    required this.email,
    this.providerAccountId,
    this.displayName,
  });

  final EmailProviderType provider;

  /// Normalized (trimmed, lowercase) sender address.
  final String email;

  /// The provider's stable id for the account, when it gives one.
  final String? providerAccountId;
  final String? displayName;
}

/// Why connecting or getting permission failed.
enum EmailAuthFailure {
  /// The student closed the sign-in screen.
  canceled,

  /// The account was chosen but the send permission wasn't granted.
  permissionNotGranted,

  /// The app's registration with the provider is wrong (developer problem).
  configuration,

  /// Sign-in couldn't be shown or finished (e.g. no internet).
  unavailable,

  unknown,
}

class EmailAuthException implements Exception {
  const EmailAuthException(this.failure, [this.details]);

  final EmailAuthFailure failure;

  /// Technical details for troubleshooting. May contain an address; never
  /// log it.
  final String? details;

  /// Plain-language explanation for the student or parent.
  String get message => switch (failure) {
    EmailAuthFailure.canceled => 'Sign-in was cancelled. Nothing was changed.',
    EmailAuthFailure.permissionNotGranted =>
      'HomeworkMailer needs permission to send email from this account. '
          'Try again and allow “Send email on your behalf”. If this is a '
          'school account, the school may block outside apps – ask the '
          'school’s IT administrator whether HomeworkMailer can be approved.',
    EmailAuthFailure.configuration =>
      'Google sign-in isn’t set up correctly for this copy of the app. '
          'This needs to be fixed by whoever built the app.',
    EmailAuthFailure.unavailable =>
      'Google sign-in couldn’t open. Check the internet connection and try '
          'again.',
    EmailAuthFailure.unknown =>
      'Something went wrong while connecting. Please try again.',
  };

  @override
  String toString() => 'EmailAuthException(${failure.name})';
}

/// One email provider (Gmail, later Outlook, …). Every provider offers the
/// same connect / check / disconnect / send operations.
abstract interface class EmailProvider {
  EmailProviderType get type;

  /// Shows the provider's own sign-in and permission screens and returns
  /// the chosen account. Must be started by a tap. Throws
  /// [EmailAuthException].
  Future<EmailAccount> connect();

  /// True if [account] still allows sending, checked without showing any
  /// screens. False if the student must reconnect.
  Future<bool> canSend(EmailAccount account);

  /// Removes this app's permission for [account] and signs out.
  Future<void> disconnect(EmailAccount account);

  /// Sends a complete MIME message as [account]. Returns the provider's id
  /// for the sent message. Throws [EmailSendException]. Never retries by
  /// itself.
  Future<String?> send(EmailAccount account, List<int> mimeMessage);
}

/// Why sending failed, and whether the email might have gone out anyway.
enum SendFailure {
  /// No internet; nothing was sent.
  offline(retryable: true),

  /// Permission expired or was removed; the student must reconnect.
  needsReconnect(retryable: false),

  /// The provider refused the message (e.g. a bad address).
  rejected(retryable: false),

  /// The message is bigger than the provider allows.
  tooLarge(retryable: false),

  /// Too many emails sent recently; wait and try again.
  rateLimited(retryable: true),

  /// The provider had a temporary problem; nothing was sent.
  serverError(retryable: true),

  /// The connection broke after the email was handed over, so it may or may
  /// not have been sent. Never retried automatically.
  ambiguous(retryable: false);

  const SendFailure({required this.retryable});

  /// Safe to try again automatically: the email certainly wasn't sent.
  final bool retryable;
}

class EmailSendException implements Exception {
  const EmailSendException(this.failure, [this.details]);

  final SendFailure failure;

  /// Technical details (status code, provider reason). No personal data.
  final String? details;

  @override
  String toString() =>
      'EmailSendException(${failure.name}${details == null ? '' : ': $details'})';
}
