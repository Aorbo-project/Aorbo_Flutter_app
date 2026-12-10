import 'package:arobo_app/auth/turnstile_token.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('shouldRequestTurnstile', () {
    test('skips native mobile clients', () {
      expect(
        shouldRequestTurnstile(isWeb: false, siteKey: '0x4AAAAAA_SITE_KEY', host: 'app.aorbotreks.co.in'),
        isFalse,
      );
    });

    test('skips empty site keys and localhost hosts', () {
      expect(
        shouldRequestTurnstile(isWeb: true, siteKey: '', host: 'app.aorbotreks.co.in'),
        isFalse,
      );
      for (final h in ['localhost', '127.0.0.1', '::1', '10.0.2.2']) {
        expect(
          shouldRequestTurnstile(isWeb: true, siteKey: '0x4AAAAAA_SITE_KEY', host: h),
          isFalse,
          reason: h,
        );
      }
    });

    test('requires Turnstile on live web host when site key is configured', () {
      expect(
        shouldRequestTurnstile(isWeb: true, siteKey: '0x4AAAAAA_SITE_KEY', host: 'app.aorbotreks.co.in'),
        isTrue,
      );
    });
  });

  test('fetchTurnstileToken returns null on non-web VM', () async {
    expect(await fetchTurnstileToken(siteKey: '0x4AAAAAA_SITE_KEY', action: 'request_otp'), isNull);
  });
}
