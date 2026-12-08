import 'package:firebase_crashlytics/firebase_crashlytics.dart';

import 'package:arobo_app/platform/app_platform.dart';

/// Crashlytics for the installed apps; nothing in the web app (Crashlytics has no
/// browser version: every call there failed with MissingPluginException, 8 Dec 2026).
/// The web app's crashes still reach our admin panel through CrashReportService.
///
/// Use `CrashLog.instance?.log(...)` instead of `FirebaseCrashlytics.instance`:
/// test/app_platform_guard_test.dart fails on a direct call anywhere else.
class CrashLog {
  CrashLog._();

  static FirebaseCrashlytics? get instance =>
      AppPlatform.isWeb ? null : FirebaseCrashlytics.instance;
}
