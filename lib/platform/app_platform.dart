import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

/// Where this copy of the app runs: the Android app, the iPhone app, or the web app
/// (app.aorbotreks.com, owner 8 Dec 2026: iPhone users and people who don't install).
///
/// The ONE place that reads `dart:io` Platform. In a browser, `Platform.isAndroid`
/// throws, and Flutter's `defaultTargetPlatform` says "android" on an Android phone's
/// Chrome, so neither may decide app-only work. test/app_platform_guard_test.dart
/// fails if any other file reads `Platform.is...`.
class AppPlatform {
  AppPlatform._();

  /// Running in a browser (the web app).
  static bool get isWeb => kIsWeb;

  /// The installed Android app (never the web app on an Android phone).
  static bool get isAndroidApp => !kIsWeb && Platform.isAndroid;

  /// The installed iPhone app (never the web app on an iPhone).
  static bool get isIOSApp => !kIsWeb && Platform.isIOS;

  /// Sent to the server as the client platform: 'web', 'ios' or 'android'.
  static String get name => kIsWeb ? 'web' : (Platform.isIOS ? 'ios' : 'android');
}
