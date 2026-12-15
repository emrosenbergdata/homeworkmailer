import 'package:homeworkmailer/email/email_provider.dart';

/// Email provider for tests: "connects" whatever account it's given.
class FakeEmailProvider implements EmailProvider {
  FakeEmailProvider({this.nextAccount, this.failure});

  EmailAccount? nextAccount;
  EmailAuthFailure? failure;
  bool sendAllowed = true;
  final disconnected = <String>[];

  @override
  EmailProviderType get type => EmailProviderType.gmail;

  @override
  Future<EmailAccount> connect() async {
    if (failure != null) throw EmailAuthException(failure!);
    return nextAccount ??
        const EmailAccount(
          provider: EmailProviderType.gmail,
          email: 'student@gmail.com',
          providerAccountId: '123',
        );
  }

  @override
  Future<bool> canSend(EmailAccount account) async => sendAllowed;

  /// Messages "sent", and what the next sends should do (null = succeed).
  final sent = <List<int>>[];
  final sendResults = <SendFailure?>[];

  @override
  Future<String?> send(EmailAccount account, List<int> mimeMessage) async {
    final failure = sendResults.isEmpty ? null : sendResults.removeAt(0);
    if (failure != null) throw EmailSendException(failure);
    sent.add(mimeMessage);
    return 'gmail-id-${sent.length}';
  }

  @override
  Future<void> disconnect(EmailAccount account) async =>
      disconnected.add(account.email);
}
