import 'package:flutter/foundation.dart';

import 'turnstile_token_stub.dart'
    if (dart.library.js_interop) 'turnstile_token_web.dart' as impl;

/// Hosts that skip Cloudflare Turnstile verification (local dev laptops).
@visibleForTesting
bool isLocalTurnstileHost(String host) {
  final h = host.trim().toLowerCase();
  return h == 'localhost' || h == '127.0.0.1' || h == '::1' || h == '10.0.2.2';
}

/// Whether the current client should request a Turnstile token before OTP calls.
@visibleForTesting
bool shouldRequestTurnstile({
  required bool isWeb,
  required String siteKey,
  required String host,
}) {
  if (!isWeb) return false;
  if (siteKey.trim().isEmpty) return false;
  return !isLocalTurnstileHost(host);
}

/// Fetches a Turnstile verification token on web builds; returns null on native
/// platforms or when Turnstile is skipped (e.g., localhost dev). Throws
/// [TurnstileRequiredException] only if a required web check could not complete.
Future<String?> fetchTurnstileToken({
  required String siteKey,
  required String action,
}) =>
    impl.fetchTurnstileTokenImpl(siteKey: siteKey, action: action);

class TurnstileRequiredException implements Exception {
  const TurnstileRequiredException();
  @override
  String toString() => 'Please complete the security check and try again.';
}
