import 'dart:async';
import 'package:arobo_app/web/direct_route.dart';
import 'dart:ui';

import 'package:arobo_app/app_update/app_update_gate.dart';
import 'package:arobo_app/app_update/app_version_info.dart';
import 'package:arobo_app/app_update/install_id.dart';
import 'package:arobo_app/services/native_crash_reporter.dart';
import 'package:arobo_app/controller/auth_controller.dart';
import 'package:arobo_app/firebase_options.dart';
import 'package:arobo_app/giveaway/referral_links.dart';
import 'package:arobo_app/legal/legal_service.dart';
import 'package:arobo_app/repository/repository.dart';
import 'package:arobo_app/routes/app_route_observer.dart';
import 'package:arobo_app/routes/routes.dart';
import 'package:arobo_app/services/push_router.dart';
import 'package:arobo_app/utils/Preferences.dart';
import 'package:arobo_app/utils/app_theme.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:arobo_app/layout/app_viewport.dart';
import 'package:arobo_app/layout/web_phone_width.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:sizer/sizer.dart';

import 'services/ad_consent_service.dart';
import 'services/analytics_service.dart';
import 'services/crash_report_service.dart';
import 'utils/shared_preferences.dart';
import 'package:arobo_app/integrity/play_integrity_service.dart';
import 'package:arobo_app/security/security_config.dart';
import 'package:arobo_app/security/security_guard.dart';
import 'package:arobo_app/platform/app_platform.dart';
import 'package:arobo_app/services/crash_log.dart';

// Android calls this by name in a background isolate. Without the entry-point mark the
// release build drops it (20 Nov 2026, iQOO log: "NoSuchMethodError: No top-level getter
// '_firebaseMessagingBackgroundHandler' declared" on every background push).
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Message received while app is terminated/in background — system tray handles display.
}

SpUtil? sp;

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

const AndroidNotificationChannel _fcmChannel = AndroidNotificationChannel(
  'trek_platform_events',
  'Aorbo Notifications',
  description: 'Booking, payment, and trek updates',
  importance: Importance.high,
);

bool _signedIn() => sp?.getBool(SpUtil.isLoggedIn) == true;

/// A tap on a re-posted foreground push (its payload is the push data).
void _onLocalNotificationTap(NotificationResponse response) {
  final data = decodePushPayload(response.payload);
  if (data != null) PendingPush.instance.save(data, signedIn: _signedIn());
}

Future<void> _initLocalNotifications() async {
  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  const initSettings = InitializationSettings(android: androidInit);
  await _localNotifications.initialize(
    initSettings,
    onDidReceiveNotificationResponse: _onLocalNotificationTap,
  );
  // The app was started by tapping one of those local notifications.
  final launch = await _localNotifications.getNotificationAppLaunchDetails();
  final launchResponse = launch?.notificationResponse;
  if (launch?.didNotificationLaunchApp == true && launchResponse != null) {
    _onLocalNotificationTap(launchResponse);
  }

  await _localNotifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.createNotificationChannel(_fcmChannel);
}


// Resolves once Firebase/Preferences/Repository are ready. runApp() no
// longer waits on this — splash_screen.dart awaits it right before it first
// needs `sp`/the network stack, which is ~800ms into its own animation,
// comfortably after this normally finishes. Previously all of this was
// awaited BEFORE runApp(), so Flutter couldn't draw its first frame until
// it completed — the native splash sat on a blank screen for ~900ms with
// zero visual activity before the logo even appeared.
late Future<void> appBootstrapFuture;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Web app speed (20 Dec 2026): use the direct IPv6 address when it answers (~0.1 s, else no change).
  await DirectRoute.choose();

  // Release builds write NOTHING to the device log. debugPrint (unlike the
  // `logger` package, which is already debug-only) prints in release too,
  // and anything in logcat is readable over adb / by bug-report tools — the
  // request log used to dump full Authorization headers there.
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }

  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint(
      '╔══ UNCAUGHT ZONE ERROR ══╗\n$error\n$stack\n╚═════════════════════════╝',
    );
    // Firebase may not be initialized yet this early in the timeline now —
    // guard so a startup-time error doesn't throw again inside its own
    // handler.
    if (!AppPlatform.isWeb) {
      try {
        CrashLog.instance?.recordError(error, stack, fatal: true);
      } catch (_) {}
    }
    // Mirrors into Aorbo's own admin panel (Admin > Crash Analytics) so
    // customer app crashes show up next to vendor/admin web ones instead of
    // only being visible in the separate Firebase console. Never awaited —
    // must not delay returning from an error handler.
    CrashReportService.instance.report(error, stack, fatal: true);
    // Swallow only in debug. In release, let it surface so OS/store vitals
    // report it — silent swallowing ships invisible crashes.
    return kDebugMode;
  };

  // Play Console (20 Nov 2026), large screens: a tablet or foldable is never
  // locked, not even for the first frames - the display size is known here
  // already. Phones start portrait-locked; AppViewport re-applies the same rule
  // (orientationsFor) when a foldable opens or closes.
  final firstView = PlatformDispatcher.instance.views.isEmpty ? null : PlatformDispatcher.instance.views.first;
  if (firstView != null && firstView.devicePixelRatio > 0) {
    SystemChrome.setPreferredOrientations(orientationsFor(firstView.physicalSize / firstView.devicePixelRatio));
  }

  // Play Console (20 Nov 2026), edge-to-edge: Android 15+ draws the app under the
  // status and navigation bars (targetSdk 36); do the same on older Android so
  // every phone looks alike. Screens keep their content clear of the bars with
  // SafeArea / MediaQuery padding. No bar colours are set anywhere (those
  // setters are deprecated on Android 15).
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  // Flush buffered Performance-Insights analytics events when the app is
  // hidden / paused, so nothing is lost between the 12s auto-flushes.
  AppLifecycleListener(
    onHide: AnalyticsService.instance.flush,
    onPause: AnalyticsService.instance.flush,
  );

  appBootstrapFuture = _bootstrap();

  runApp(const MyApp());
}

Future<void> _bootstrap() async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Crashlytics has no web version: the web app reports to our own admin panel only.
  if (!AppPlatform.isWeb) {
    await CrashLog.instance?.setCrashlyticsCollectionEnabled(!kDebugMode);
  }
  FlutterError.onError = (FlutterErrorDetails details) {
    if (!AppPlatform.isWeb) CrashLog.instance?.recordFlutterFatalError(details);
    // Same admin-panel mirror as the PlatformDispatcher handler above, for
    // errors Flutter's own framework catches (widget build/layout/paint)
    // rather than uncaught async ones.
    CrashReportService.instance.report(
      details.exception,
      details.stack,
      fatal: true,
    );
  };
  await Preferences.initPref();
  sp = await SpUtil.getInstance();
  // Remote security switches (last fetched values, local, fast) must be in
  // place before the API client builds its TLS layer.
  await SecurityConfig.loadCached();
  // This build's version/build number, for the X-App-* headers every API
  // request carries (force update). Never throws; headers are just left out
  // if it fails.
  await AppVersionInfo.load();
  // Anonymous install code for the per-build app health counts (X-App-Install).
  await InstallId.load();
  // An Android-level crash from the last run, recorded natively (NativeCrashRecorder.kt).
  unawaited(NativeCrashReporter.sendPending());
  await Repository().initRepo();

  _deferredInit();
}

void _deferredInit() {
  Future(() async {
    // Scan E1: notification taps, wired before the AdMob / consent /
    // permission awaits below so no early tap is missed.
    PushTapCapture.start(signedIn: _signedIn);

    // Play Integrity: prepare the token provider now so the first protected
    // request (usually OTP on the login screen) doesn't wait for it. Replaces
    // the old Firebase App Check activation, whose tokens nothing verified and
    // which spent the same Play Integrity quota.
    PlayIntegrityService.instance.warmUp();
    // Remote-config refresh + tamper scan now and on every return to the app.
    SecurityGuard.instance.start();

    // Legal documents (Terms, Privacy, ...): cached list now, fresh one in
    // the background — the sign-in screen's links use it.
    LegalService.instance.warmUp();

    // Referral links (App Links) + the Play install referrer, read once —
    // the code waits for the sign-up screen to pre-fill it.
    ReferralLinkCapture.instance
        .start(isLoggedIn: () => sp?.getBool(SpUtil.isLoggedIn) == true)
        .catchError((Object e) => debugPrint('ReferralLinkCapture failed: $e'));

    // The web app (8 Dec 2026): no ads, no push yet (a browser asks for notifications
    // only after the person chooses it; iPhone needs Add to Home Screen first).
    if (AppPlatform.isWeb) return;

    // AdMob — off the critical path. Real ads in release builds (AdConfig.useRealAds); the test devices get test ads.
    // UMP consent is resolved first; nothing requests an ad until
    // AdConsentService.instance.canRequestAds is true.
    // Started after home is up, not during the splash (AdConsentService.start).
    unawaited(AdConsentService.instance.start());

    try {
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
            alert: true,
            badge: true,
            sound: true,
          );
    } catch (e) {
      debugPrint('FCM foreground options failed: $e');
    }

    try {
      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        announcement: false,
        badge: true,
        carPlay: false,
        criticalAlert: false,
        provisional: false,
        sound: true,
      );
    } catch (e) {
      debugPrint('Notification permission request failed: $e');
    }

    if (!AppPlatform.isIOSApp) {
      FirebaseMessaging.onBackgroundMessage(
        _firebaseMessagingBackgroundHandler,
      );

      try {
        await _initLocalNotifications();
      } catch (e) {
        debugPrint('Local notifications init failed: $e');
      }
    }

    FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
      if (AppPlatform.isIOSApp) return;

      final notification = message.notification;
      final title = notification?.title ?? message.data['title'];
      final body = notification?.body ?? message.data['body'];
      if (title == null && body == null) return;

      try {
        await _localNotifications.show(
          message.hashCode,
          title,
          body,
          NotificationDetails(
            android: AndroidNotificationDetails(
              _fcmChannel.id,
              _fcmChannel.name,
              channelDescription: _fcmChannel.description,
              importance: Importance.high,
              priority: Priority.high,
            ),
          ),
          // So a tap on it opens the same screen as a tap on the original.
          payload: encodePushPayload(message.data),
        );
      } catch (e) {
        debugPrint('Failed to show foreground notification: $e');
      }
    });

    FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
      try {
        Get.find<AuthController>().registerFcmToken(newToken);
      } catch (e) {
        debugPrint('onTokenRefresh: AuthController not available yet: $e');
      }
    });
  });
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // The layout is dense and built on fixed `sizer` sizes with no reflow, so
  // an unbounded OS "Font size" setting (Android goes to ~1.3–2.0x) tears
  // screens apart — and ~150 Text widgets already pin TextScaler.linear(1.0)
  // individually, which just makes a large-font device look half-scaled.
  // Clamp app-wide to a small band instead: a little accessibility headroom,
  // no blow-out. Raise the ceiling once per-screen layouts are reflow-safe.
  static const double _minTextScale = 1.0;
  static const double _maxTextScale = 1.15;

  @override
  Widget build(BuildContext context) {
    // Tablets, foldables and split-screen get a phone-shaped canvas
    // (lib/layout/app_viewport.dart); phones are drawn exactly as before.
    return AppViewport(
      // Web on a computer: a phone-shaped canvas (lib/layout/app_viewport.dart).
      maxWidthPerHeight: AppPlatform.isWeb ? kWebPhoneWidthPerHeight : null,
      // Web on a touch phone: always the full screen, even if the browser reports a
      // desktop-wide page (lib/layout/web_phone_width.dart).
      fillWidthAt: AppPlatform.isWeb ? webPhoneWidth() : null,
      child: Sizer(
      builder: (context, orientation, deviceType) {
        return GetMaterialApp(
          // Browser tab name on web (was the bare address); Android's recent-apps label.
          title: 'AORBO Treks',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          initialRoute: '/',
          getPages: routes,
          navigatorObservers: [appRouteObserver],
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(
                textScaler: mq.textScaler.clamp(
                  minScaleFactor: _minTextScale,
                  maxScaleFactor: _maxTextScale,
                ),
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          routingCallback: (routing) {
            final screen = routing?.current;
            if (screen == null || screen.isEmpty) return;
            // Once "Update required" is up, nothing may navigate away.
            AppUpdateGate.instance.onRouteChanged(screen);
            // Crash reports name the screen they happened on.
            CrashReportService.currentScreen = screen;
            // The very first route push happens synchronously during
            // runApp()'s initial build — now potentially before
            // appBootstrapFuture's Firebase.initializeApp() has completed,
            // since that no longer blocks runApp(). Accessing
            // FirebaseCrashlytics.instance before Firebase is ready throws,
            // which in release mode renders as a blank gray ErrorWidget —
            // this guard is what keeps that from ever surfacing to the user.
            try {
              CrashLog.instance?.log('Screen: $screen');
            } catch (_) {}
          },
        );
      },
    ),
    );
  }
}
