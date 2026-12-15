import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

import '../domain/email_address.dart';
import 'email_provider.dart';
import 'gmail_api.dart';

/// Gmail through Google sign-in and the Gmail API (spec §2.2).
///
/// Asks only for the `gmail.send` permission: the app can send mail as the
/// student but can't read, change or delete anything. Google Play services
/// on the phone keeps the sign-in and tokens; the app never sees a password
/// and stores no token itself.
class GmailProvider implements EmailProvider {
  GmailProvider({required this.webClientId, GmailApi? api})
    : _api = api ?? GmailApi();

  /// The "Web application" OAuth client id from Google Cloud. Android's
  /// sign-in needs it; it is public, not a secret.
  final String webClientId;
  final GmailApi _api;

  static const sendScope = 'https://www.googleapis.com/auth/gmail.send';

  Future<void>? _initialized;

  Future<void> _init() => _initialized ??= GoogleSignIn.instance.initialize(
    serverClientId: webClientId,
  );

  @override
  EmailProviderType get type => EmailProviderType.gmail;

  @override
  Future<EmailAccount> connect() async {
    await _init();
    final GoogleSignInAccount user;
    try {
      user = await GoogleSignIn.instance.authenticate(
        scopeHint: const [sendScope],
      );
    } on GoogleSignInException catch (e) {
      throw EmailAuthException(_failureFor(e.code), e.description);
    }
    try {
      // Shows Google's permission screen if needed.
      await user.authorizationClient.authorizeScopes(const [sendScope]);
    } on GoogleSignInException catch (e) {
      final failure = _failureFor(e.code);
      throw EmailAuthException(
        failure == EmailAuthFailure.canceled
            ? EmailAuthFailure.permissionNotGranted
            : failure,
        e.description,
      );
    }
    return EmailAccount(
      provider: type,
      email: EmailAddress.normalize(user.email),
      providerAccountId: user.id,
      displayName: user.displayName,
    );
  }

  @override
  Future<bool> canSend(EmailAccount account) async =>
      await accessToken(account, prompt: false) != null;

  /// A short-lived token for sending as [account], or null if the student
  /// must reconnect. With [prompt], Google may show its permission screen.
  Future<String?> accessToken(
    EmailAccount account, {
    required bool prompt,
  }) async {
    await _init();
    try {
      final tokens = await GoogleSignInPlatform.instance
          .clientAuthorizationTokensForScopes(
            ClientAuthorizationTokensForScopesParameters(
              request: AuthorizationRequestDetails(
                scopes: const [sendScope],
                userId: account.providerAccountId,
                email: account.email,
                promptIfUnauthorized: prompt,
              ),
            ),
          );
      return tokens?.accessToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      throw EmailAuthException(_failureFor(e.code), e.description);
    }
  }

  @override
  Future<String?> send(EmailAccount account, List<int> mimeMessage) async {
    final String? token;
    try {
      token = await accessToken(account, prompt: false);
    } on EmailAuthException catch (e) {
      throw EmailSendException(
        e.failure == EmailAuthFailure.unavailable
            ? SendFailure.offline
            : SendFailure.needsReconnect,
        e.failure.name,
      );
    }
    if (token == null) {
      throw const EmailSendException(SendFailure.needsReconnect);
    }
    try {
      return await _api.send(token, mimeMessage);
    } on EmailSendException catch (e) {
      if (e.failure != SendFailure.needsReconnect) rethrow;
      // The token may simply have expired. Gmail rejected the request, so
      // nothing was sent: get a fresh token and try once more.
      await GoogleSignIn.instance.authorizationClient.clearAuthorizationToken(
        accessToken: token,
      );
      final fresh = await accessToken(account, prompt: false);
      if (fresh == null) rethrow;
      return _api.send(fresh, mimeMessage);
    }
  }

  @override
  Future<void> disconnect(EmailAccount account) async {
    await _init();
    try {
      // Revoking needs the plugin to know the account, which it learns
      // from a token request.
      await accessToken(account, prompt: false);
      await GoogleSignIn.instance.disconnect();
    } on Object {
      // Still forget the account locally; the student can also remove
      // access at myaccount.google.com → Security → Third-party apps.
      await GoogleSignIn.instance.signOut();
    }
  }

  static EmailAuthFailure _failureFor(GoogleSignInExceptionCode code) =>
      switch (code) {
        GoogleSignInExceptionCode.canceled ||
        GoogleSignInExceptionCode.interrupted => EmailAuthFailure.canceled,
        GoogleSignInExceptionCode.clientConfigurationError ||
        GoogleSignInExceptionCode.providerConfigurationError =>
          EmailAuthFailure.configuration,
        GoogleSignInExceptionCode.uiUnavailable => EmailAuthFailure.unavailable,
        _ => EmailAuthFailure.unknown,
      };
}
