import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'email_provider.dart';

/// The one Gmail API call the app makes: users.messages.send, with the
/// whole MIME message uploaded as is (up to 35 MB).
class GmailApi {
  GmailApi({http.Client? client, Future<bool> Function()? isOnline})
    : _client = client ?? http.Client(),
      _isOnline = isOnline ?? _canReachGmail;

  final http.Client _client;
  final Future<bool> Function() _isOnline;

  static final sendUri = Uri.parse(
    'https://gmail.googleapis.com/upload/gmail/v1/users/me/messages/send'
    '?uploadType=media',
  );

  /// How long to wait for Gmail before treating the result as unknown.
  static const timeout = Duration(minutes: 3);

  /// Sends [mime] and returns Gmail's message id. Throws
  /// [EmailSendException].
  Future<String?> send(String accessToken, List<int> mime) async {
    // Checked first so "no internet" is reported as certainly-not-sent.
    if (!await _isOnline()) throw const EmailSendException(SendFailure.offline);

    final http.Response response;
    try {
      response = await _client
          .post(
            sendUri,
            headers: {
              'Authorization': 'Bearer $accessToken',
              'Content-Type': 'message/rfc822',
            },
            body: mime,
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const EmailSendException(SendFailure.ambiguous, 'timeout');
    } on Exception catch (e) {
      // Failing to even connect means nothing was sent; any other break
      // might have happened after Gmail received the email.
      final text = e.toString();
      final notConnected = const [
        'Failed host lookup',
        'Network is unreachable',
        'Connection refused',
        'No route to host',
      ].any(text.contains);
      throw EmailSendException(
        notConnected ? SendFailure.offline : SendFailure.ambiguous,
        e.runtimeType.toString(),
      );
    }
    return parseResponse(response.statusCode, response.body);
  }

  /// Maps Gmail's answer to a message id or a [SendFailure].
  static String? parseResponse(int status, String body) {
    if (status >= 200 && status < 300) {
      try {
        return (jsonDecode(body) as Map<String, Object?>)['id'] as String?;
      } on Object {
        return null; // Sent, but no id to record.
      }
    }
    final reason = _errorReason(body);
    final details = 'HTTP $status${reason == null ? '' : ' $reason'}';
    final failure = switch (status) {
      401 => SendFailure.needsReconnect,
      403 when _rateReasons.contains(reason) => SendFailure.rateLimited,
      403 => SendFailure.needsReconnect,
      413 => SendFailure.tooLarge,
      429 => SendFailure.rateLimited,
      >= 500 => SendFailure.serverError,
      _ when body.toLowerCase().contains('too large') => SendFailure.tooLarge,
      _ => SendFailure.rejected,
    };
    throw EmailSendException(failure, details);
  }

  static const _rateReasons = {
    'rateLimitExceeded',
    'userRateLimitExceeded',
    'dailyLimitExceeded',
  };

  static String? _errorReason(String body) {
    try {
      final error = (jsonDecode(body) as Map<String, Object?>)['error'];
      if (error is! Map) return null;
      final errors = error['errors'];
      if (errors is List && errors.isNotEmpty && errors.first is Map) {
        return (errors.first as Map)['reason'] as String?;
      }
      return error['status'] as String?;
    } on Object {
      return null;
    }
  }

  static Future<bool> _canReachGmail() async {
    try {
      final result = await InternetAddress.lookup('gmail.googleapis.com')
          .timeout(const Duration(seconds: 10));
      return result.isNotEmpty;
    } on Object {
      return false;
    }
  }
}
