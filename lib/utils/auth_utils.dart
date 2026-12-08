import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'ist_date_utils.dart';
import 'package:arobo_app/platform/app_platform.dart';



class AuthUtils {

  AuthUtils._();



  static String? validateRequestFields(List<String> requiredFields, Map<String, dynamic> body) {
    if (requiredFields.contains('mobile') && body['mobile']?.toString().length != 10) {
      return 'Check Your Mobile Number';
    }

    if (requiredFields.contains('otp') && body['otp']?.toString().length != 6) {
      return 'Check Your Otp';
    }

    if (requiredFields.contains('email') && !(body['email']?.toString().contains('@gmail.com') ?? false)) {
      return 'Check Your Email Id';
    }

    List<String> missingFields = requiredFields.where((field) {
      var value = body[field];
      return value == null ||
          value == '' ||
          (value is List && value.isEmpty);
    }).toList();

    if (missingFields.isNotEmpty) {
      return 'Missing required fields: ${missingFields.join(", ")}';
    }

    return null;
  }

  static Future<String?> getAppVersion() async {
    final packageInfo = await PackageInfo.fromPlatform();
    return packageInfo.version;
  }

  static Future<String?> getDeviceId() async {
    DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();

    if (kIsWeb) {
      WebBrowserInfo webInfo = await deviceInfo.webBrowserInfo;
      return webInfo.userAgent;
    }

    if (AppPlatform.isAndroidApp) {
      AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
      return androidInfo.id;
    }

    if (AppPlatform.isIOSApp) {
      IosDeviceInfo iosInfo = await deviceInfo.iosInfo;
      return iosInfo.identifierForVendor;
    }

    return null;
  }

  /// Human-readable device model (e.g. "Pixel 8", "iPhone15,2") for the
  /// admin's "Logins & Devices" view — same fields captured, richer detail.
  static Future<String?> getDeviceModel() async {
    try {
      DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();

      if (kIsWeb) {
        WebBrowserInfo webInfo = await deviceInfo.webBrowserInfo;
        return webInfo.browserName.name;
      }

      if (AppPlatform.isAndroidApp) {
        AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
        return '${androidInfo.manufacturer} ${androidInfo.model}'.trim();
      }

      if (AppPlatform.isIOSApp) {
        IosDeviceInfo iosInfo = await deviceInfo.iosInfo;
        return iosInfo.utsname.machine;
      }
    } catch (_) {
      // Best-effort — never block login over device-info collection.
    }
    return null;
  }

  /// OS name + version (e.g. "Android 14", "iOS 17.4").
  static Future<String?> getOsVersion() async {
    try {
      DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();

      if (AppPlatform.isAndroidApp) {
        AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
        return 'Android ${androidInfo.version.release}';
      }

      if (AppPlatform.isIOSApp) {
        IosDeviceInfo iosInfo = await deviceInfo.iosInfo;
        return 'iOS ${iosInfo.systemVersion}';
      }
    } catch (_) {
      // Best-effort — never block login over device-info collection.
    }
    return null;
  }

  static String getSource() {
    if (kIsWeb) return "web";
    if (AppPlatform.isAndroidApp) return "android";
    if (AppPlatform.isIOSApp) return "ios";
    return "unknown";
  }

  static String formatPrice(String price) {
    final number = double.tryParse(price) ?? 0;
    final formatter = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    );
    return formatter.format(number);
  }

  static String formatDateTime(String? dateString) {
    if (dateString == null || dateString.isEmpty) {
      return '-';
    }
    return ISTDateUtils.formatDateTimeSlash(dateString, fallback: dateString);
  }

  // NOTE: unlike formatDateTime above, this is fed an already-IST wall-clock
  // DateTime.toString() (from TrekDetailDataExtension.departureDateTimeFromStages,
  // itself parsed from the naive IST "yyyy-MM-dd hh:mm a" trek_stages string) —
  // NOT a raw backend UTC timestamp. Routing this through ISTDateUtils would
  // double-shift it by another +5:30, so it stays on plain DateTime.parse.
  static String formatDateTimeWithHourDecrease(String? dateString, int hoursToDecrease) {
    if (dateString == null || dateString.isEmpty) {
      return '-';
    }

    try {
      final dateTime = DateTime.parse(dateString);
      final decreasedDateTime = dateTime.subtract(Duration(hours: hoursToDecrease));
      return DateFormat('dd/MM/yyyy hh:mm a').format(decreasedDateTime);
    } catch (e) {
      return dateString;
    }
  }

}