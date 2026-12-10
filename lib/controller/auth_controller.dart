import 'dart:async';
import 'dart:convert';

import 'package:arobo_app/app_update/app_update_policy.dart';
import 'package:arobo_app/giveaway/referral_links.dart';
import 'package:arobo_app/legal/legal_service.dart';
import 'package:arobo_app/main.dart';
import 'package:arobo_app/utils/shared_preferences.dart';
import 'package:dio/dio.dart' show Options, DioException;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../models/auth/verify_otp_modal.dart';
import '../repository/network_url.dart';
import '../repository/referral_repository.dart';
import '../repository/repository.dart';
// RateLimitException is defined in repository.dart — no separate import needed
import '../utils/auth_utils.dart';
import '../utils/custom_snackbar.dart';
import '../widgets/logger.dart';
import '../repository/app_env.dart';
import 'package:arobo_app/security/device_key_service.dart';
import 'package:arobo_app/services/session_teardown.dart';
import 'package:arobo_app/platform/app_platform.dart';
import 'package:arobo_app/services/crash_log.dart';
import 'package:arobo_app/auth/turnstile_token.dart';

class AuthController extends GetxController {
  Repository repository = Repository();
  Rx<VerifyOtpModal> verifyOtpModal = VerifyOtpModal().obs;
  Rx<TextEditingController> phoneNumberLoginTextField = TextEditingController().obs;
  Rx<TextEditingController> otpTextField = TextEditingController().obs;
  // Optional referral code typed on the OTP screen (shown only for a NEW
  // number — see [lastNumberIsExisting]). As the user types, validate
  // referralCode() checks it live and fills referralMessage / referralIsValid
  // so a typo is caught before the OTP completes. The code then rides along
  // with verifyOtp() and the backend applies it in the same request that
  // creates the account; the real outcome comes back as [lastReferralResult].
  Rx<TextEditingController> referralCodeTextField = TextEditingController().obs;
  final RxString referralMessage = ''.obs; // "You'll get ₹50 off…" / error text
  final RxBool referralIsValid = false.obs; // result of the last live check
  final RxBool referralChecking = false.obs; // live check in flight
  // Set from requestOtp — true when the entered number already has an account,
  // so the OTP screen hides the referral field (codes are signup-only).
  final RxBool lastNumberIsExisting = false.obs;
  // The applied:true/false outcome from the last verifyOtp, shown as a
  // persistent banner that survives into the dashboard.
  final Rxn<ReferralResult> lastReferralResult = Rxn<ReferralResult>();
  // Exact backend message from the last failed verifyOtp — so the OTP screen
  // can show "OTP has expired…" vs "Incorrect OTP…" instead of a generic line.
  final RxString otpErrorMessage = ''.obs;
  // True when this sign-in cancelled a pending account-deletion request
  // (verify-otp `accountDeletionCancelled`); shown once as a snackbar.
  final RxBool deletionCancelledOnLogin = false.obs;
  RxBool isLoading = false.obs;
  RxBool isProfileLoading = false.obs;
  RxBool isPhoneValid = false.obs;
  // Populated by resendOtp when server returns 429 with wait_seconds
  RxInt resendWaitSeconds = 0.obs;

  // Set by requestOtp when the number already has a still-valid code and its
  // resend wait is running ("Change number" → the same number): the OTP step
  // opens on the server's countdown instead of a fresh 60s. Read once.
  int? _otpResumeSeconds;
  int? takeOtpResumeSeconds() {
    final s = _otpResumeSeconds;
    _otpResumeSeconds = null;
    return s;
  }

  bool get isLocalDev {
    final baseUrlStr = AppEnv().apiBaseUrl;
    return baseUrlStr.contains('127.0.0.1') ||
        baseUrlStr.contains('10.0.2.2') ||
        baseUrlStr.contains('localhost');
  }

  Future<String> _otpBody(String phone, String action) async {
    final token = await fetchTurnstileToken(
      siteKey: AppEnv.turnstileSiteKey,
      action: action,
    );
    final payload = <String, dynamic>{'phone': phone};
    if (token != null && token.isNotEmpty) {
      payload['turnstileToken'] = token;
    }
    return json.encode(payload);
  }

  // Send OTP to phone via backend (Message Central). Returns true on success.
  // Navigation is the caller's responsibility.
  Future<bool> requestOtp(String phone) async {
    // One send at a time: a second tap while the first is on its way does nothing
    // (Crashlytics 15-16 Oct 2026: double taps got "Please wait 59 seconds").
    if (isProfileLoading.value) return false;
    isProfileLoading.value = true;
    try {
      final body = await _otpBody(phone, 'request_otp');
      final res = await repository.postApiCall(url: NetworkUrl.loginPath, body: body);
      isProfileLoading.value = false;
      if (res != null && res['success'] == true) {
        // Referral field on the OTP screen is for new signups only.
        lastNumberIsExisting.value = res['isExistingUser'] == true;
        return true;
      }
      CustomSnackBar.show(Get.context!,
          message: res?['message'] ?? 'Failed to send OTP. Please try again.');
      return false;
    } on RateLimitException catch (e) {
      isProfileLoading.value = false;
      // The server refuses a new OTP while this number's resend wait runs.
      // If the code already sent is still valid, carry on to the code step
      // on the server's countdown (no new SMS); otherwise say how long.
      if (e.otpActive && e.waitSeconds > 0) {
        _otpResumeSeconds = e.waitSeconds;
        CustomSnackBar.show(Get.context!,
            message: 'An OTP was already sent to this number. Enter it, or request a new one when the timer ends.');
        return true;
      }
      CustomSnackBar.show(Get.context!, message: e.message);
      return false;
    } catch (e) {
      isProfileLoading.value = false;
      CustomSnackBar.show(Get.context!, message: friendlyError(e));
      return false;
    }
  }

  // Resend OTP to the same phone. Shows a snack bar on success/failure.
  // Returns true on success. On RateLimitException, sets [resendWaitSeconds]
  // so OTPController can sync its countdown timer to the server's value.
  Future<bool> resendOtp(String phone) async {
    resendWaitSeconds.value = 0;
    try {
      final body = await _otpBody(phone, 'resend_otp');
      final res = await repository.postApiCall(url: NetworkUrl.resendOtpPath, body: body);
      if (res != null && res['success'] == true) {
        CustomSnackBar.show(Get.context!, message: res['message'] ?? 'OTP sent');
        return true;
      }
      CustomSnackBar.show(Get.context!,
          message: res?['message'] ?? 'Failed to resend OTP. Please try again.');
      return false;
    } on RateLimitException catch (e) {
      resendWaitSeconds.value = e.waitSeconds;
      CustomSnackBar.show(Get.context!, message: e.message);
      return false;
    } catch (e) {
      CustomSnackBar.show(Get.context!, message: friendlyError(e));
      return false;
    }
  }

  // Persistent per-install id (not a true hardware device id) so the admin's
  // "Logins & Devices" view can tell "same phone logging in again" apart
  // from a new install — same pattern as the vendor/admin web session log.
  Future<String> _getOrCreateDeviceId() async {
    final existing = sp!.getString(SpUtil.deviceId);
    if (existing != null && existing.isNotEmpty) return existing;
    final generated =
        'dev-${DateTime.now().millisecondsSinceEpoch}-${(1000 + (DateTime.now().microsecondsSinceEpoch % 9000))}';
    await sp!.putString(SpUtil.deviceId, generated);
    return generated;
  }

  // Verify OTP with backend. Stores JWT and registers FCM on success. Returns true on success.
  Future<bool> verifyOtp(String phone, String otp, {String? referralCode}) async {
    isLoading.value = true;
    try {
      final deviceId = await _getOrCreateDeviceId();
      final source = AuthUtils.getSource();
      final platform = (source == 'android' || source == 'ios') ? 'mobile_$source' : source;
      final deviceModel = await AuthUtils.getDeviceModel();
      final osVersion = await AuthUtils.getOsVersion();
      final appVersion = await AuthUtils.getAppVersion();
      final trimmedReferral = (referralCode ?? '').trim().toUpperCase();
      // Public half of this phone's Keystore key — binds the session to the
      // device (see DeviceKeyService). Null on failure: login still works.
      final devicePublicKey = await DeviceKeyService.instance.publicKey();
      final body = json.encode({
        'phone': phone,
        'otp': otp,
        'device_id': deviceId,
        'platform': platform,
        'device_model': deviceModel,
        'os_version': osVersion,
        'app_version': appVersion,
        if (trimmedReferral.isNotEmpty) 'referral_code': trimmedReferral,
        if (devicePublicKey != null) 'devicePublicKey': devicePublicKey,
      });
      final res = await repository.postApiCall(url: NetworkUrl.verifyOtpPath, body: body);
      isLoading.value = false;
      if (res != null && res['success'] == true) {
        otpErrorMessage.value = '';
        try {
          verifyOtpModal.value = VerifyOtpModal.fromJson(res);
          final token = verifyOtpModal.value.data?.token;
          if (token == null || token.isEmpty) {
            CustomSnackBar.show(Get.context!, message: 'Invalid token received');
            return false;
          }
          final customer = verifyOtpModal.value.data?.customer;
          await sp!.putString(SpUtil.accessToken, token);
          final refreshToken = verifyOtpModal.value.data?.refreshToken;
          if (refreshToken != null && refreshToken.isNotEmpty) {
            await sp!.putString(SpUtil.refreshToken, refreshToken);
          } else {
            // backend without refresh support — make sure no stale one lingers
            await sp!.remove(SpUtil.refreshToken);
          }
          await sp!.putBool(SpUtil.sessionDeviceBound, devicePublicKey != null);
          await sp!.putBool(SpUtil.isLoggedIn, true);
          await sp!.putInt(SpUtil.userID, customer?.id ?? 0);
          // Store profile completion state so the app can prompt new/incomplete users
          await sp!.putBool(SpUtil.profileCompleted, customer?.profileCompleted ?? false);
          await sp!.putBool(SpUtil.isNewCustomer, customer?.isNewCustomer ?? false);
          CrashLog.instance?.setUserIdentifier(
            customer?.id?.toString() ?? '',
          );
          // Scan E2: a new person is signing in — the previous one's
          // bookings / profile / coupons must not be served from memory.
          SessionTeardown.dropUserControllers();
          registerFcmToken();
          // The backend applied (or rejected) the referral code inside this
          // same request — keep the outcome for the post-verify banner.
          lastReferralResult.value = verifyOtpModal.value.data?.referral;
          referralCodeTextField.value.clear();
          final data = res['data'];
          deletionCancelledOnLogin.value =
              data is Map && data['accountDeletionCancelled'] == true;
          // Signed in: a code from a referral link has had its one chance.
          unawaited(PendingReferralCode.clear());
          // The sign-in screen says "By continuing, you agree to our Terms
          // & Conditions and Privacy Policy" — record it. Fire and forget:
          // never blocks or fails the login (see LegalService).
          LegalService.instance.recordLoginAcceptance();
          return true;
        } catch (parseError) {
          logger.e('Error parsing auth response: $parseError');
          CustomSnackBar.show(Get.context!, message: 'Error processing server response');
          return false;
        }
      }
      // Surface backend error message (includes "X attempts remaining",
      // "OTP has expired. Please request a new one." and 429 messages)
      final backendMsg = (res?['message'] ?? '').toString();
      otpErrorMessage.value =
          backendMsg.isNotEmpty ? backendMsg : 'OTP verification failed';
      CustomSnackBar.show(Get.context!, message: otpErrorMessage.value);
      return false;
    } on RateLimitException catch (e) {
      isLoading.value = false;
      otpErrorMessage.value = e.message;
      CustomSnackBar.show(Get.context!, message: e.message);
      return false;
    } catch (e) {
      isLoading.value = false;
      logger.e('verifyOtp error: $e');
      otpErrorMessage.value = friendlyError(e);
      CustomSnackBar.show(Get.context!, message: otpErrorMessage.value);
      return false;
    }
  }

  // Splash-gate check: confirms the cached session is still accepted by the
  // server BEFORE splash_screen.dart routes into the authenticated app.
  // Previously splash trusted the local isLoggedIn flag alone and routed to
  // /dashboard optimistically; a stale/invalidated token only surfaced once
  // the dashboard's own calls (or registerFcmToken below) hit the 401
  // interceptor in repository.dart — which then yanked the user back to
  // login a beat after dashboard had already rendered (the splash→dashboard
  // →login flicker). This makes that check happen first, while still on
  // splash, so dashboard is only ever shown once the session is confirmed.
  //
  // Fails OPEN on anything the network layer did not treat as a refusal — a
  // timeout or dropped connection is not proof the session is dead and must
  // never force a still-valid session to log out.
  //
  // Scan E8: with a 30-min access token nearly every cold start begins with a
  // 401 TOKEN_EXPIRED. If the silent refresh then hiccups (timeout, 5xx, 429,
  // keystore busy) the interceptor KEEPS the session and hands back that 401,
  // so the raw status is not the verdict. Only [sessionEndedByServer] — set
  // by the interceptor when it really ended the session — returns false.
  Future<bool> validateSession() async {
    try {
      final accessToken = sp!.getString(SpUtil.accessToken);
      final response = await repository.dio
          .get(
            NetworkUrl.getUserProfile,
            options: Options(
              headers: accessToken != null
                  ? {'Authorization': 'Bearer $accessToken'}
                  : {},
            ),
          )
          .timeout(const Duration(seconds: 10));
      return response.statusCode == 200;
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;
      // "Update this app" (426 / 403 APP_UPDATE_REQUIRED) says nothing about
      // the session — the update screen takes over; keep the login.
      if (isAppUpdateRequired(statusCode, e.response?.data)) return true;
      return !sessionEndedByServer(e);
    } catch (_) {
      return true;
    }
  }

  // Fire-and-forget: register FCM token with backend after successful auth,
  // whenever Firebase rotates the token (see main.dart's onTokenRefresh
  // listener), and on every app open for an already-logged-in session (see
  // splash_screen.dart's checkUserLogin branch) — a session that never
  // logs in again (the common case once profileCompleted) would otherwise
  // never get a second chance to register a token that failed once.
  //
  // Retries a few times with backoff for transient failures (no internet,
  // timeout, 5xx) since those resolve on their own; does NOT retry on 4xx
  // (bad request/unauthenticated) since retrying the same call won't fix that.
  // If every attempt fails, `fcmTokenSynced` is left stale/absent on purpose
  // so the very next app open or token refresh tries again — nothing is
  // silently given up on forever.
  //
  // Errors are non-fatal — user is already logged in regardless of outcome.
  Future<void> registerFcmToken([String? tokenOverride]) async {
    // Signed out (e.g. FCM rotated the token right after Logout deleted it):
    // nothing to register it to — and an unauthenticated call would only be
    // refused.
    final accessToken = sp?.getString(SpUtil.accessToken);
    if (accessToken == null || accessToken.toString().isEmpty) return;
    try {
      final fcmToken = tokenOverride ?? await FirebaseMessaging.instance.getToken();
      if (fcmToken == null) return;

      // Already confirmed synced for this exact token — skip the network call.
      if (sp?.getString(SpUtil.fcmTokenSynced) == fcmToken) return;

      final platform = AppPlatform.name;
      const backoff = [Duration.zero, Duration(seconds: 3), Duration(seconds: 8)];

      for (var attempt = 0; attempt < backoff.length; attempt++) {
        if (attempt > 0) await Future.delayed(backoff[attempt]);
        try {
          final res = await repository.postApiCall(
            url: NetworkUrl.deviceToken,
            body: json.encode({'device_token': fcmToken, 'platform': platform}),
          );
          if (res != null && res['success'] == true) {
            await sp?.putString(SpUtil.fcmTokenSynced, fcmToken);
            logger.d('FCM token registered (attempt ${attempt + 1})');
            return;
          }
          logger.w('FCM token registration returned non-success response: $res');
        } catch (e) {
          // Auth/validation errors (4xx) won't be fixed by retrying the same
          // request; no connection, timeouts, 429 and 5xx might.
          final status = e is ApiException ? e.statusCode : null;
          final isRetryable =
              status == null || status == 429 || status >= 500;
          logger.e('FCM token registration attempt ${attempt + 1} failed: $e');
          if (!isRetryable) return;
        }
      }
      logger.e('FCM token registration failed after ${backoff.length} attempts — will retry on next app open or token refresh');
    } catch (e) {
      logger.e('FCM token registration setup failed: $e');
    }
  }

  /// Live check for the referral field on the OTP screen — catches a typo or a
  /// made-up code before the OTP completes. The actual apply happens inside
  /// verifyOtp(); this is just early feedback. Never blocks anything.
  Future<void> validateReferralCode() async {
    final code = referralCodeTextField.value.text.trim().toUpperCase();
    referralIsValid.value = false;
    if (code.isEmpty) {
      referralMessage.value = '';
      return;
    }
    if (code.length < 4) {
      referralMessage.value = 'Enter a valid code (4–16 letters or numbers)';
      return;
    }
    referralChecking.value = true;
    referralMessage.value = '';
    try {
      final phone = phoneNumberLoginTextField.value.text.trim();
      final res = await ReferralRepository().validateCode(
        code,
        phone: phone.isEmpty ? null : phone,
      );
      referralIsValid.value = res.valid;
      referralMessage.value = res.message?.isNotEmpty == true
          ? res.message!
          : (res.valid ? "You'll get ₹50 off your first trek" : "This code isn't valid");
    } catch (e) {
      logger.e('referral validate failed: $e');
      referralMessage.value = '';
    } finally {
      referralChecking.value = false;
    }
  }

  /// Reset the referral field + its check state (on Edit / going back).
  void clearReferralCode() {
    referralCodeTextField.value.clear();
    referralMessage.value = '';
    referralIsValid.value = false;
    referralChecking.value = false;
  }

  @override
  void onClose() {
    phoneNumberLoginTextField.value.dispose();
    otpTextField.value.dispose();
    referralCodeTextField.value.dispose();
    super.onClose();
  }
}
