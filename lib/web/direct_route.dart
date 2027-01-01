import 'package:dio/dio.dart';

import '../platform/app_platform.dart';
import '../repository/network_url.dart';

/// Speed (owner, 20 Dec 2026), web app only. Cloudflare's free plan sends Indian users abroad
/// (USA / Europe / Singapore), so each request took ~1.3 s; our server answers straight over IPv6
/// in ~0.1 s. api6 = the same server, DNS-only (IPv6 only, not through Cloudflare). We test it once
/// on start and use it when it answers; a network without IPv6 fails the test at once and keeps api.
/// If the direct route breaks mid-visit we go back to api: a read is sent again, a save never
/// (never a double booking or payment; the customer taps again).
class DirectRoute {
  DirectRoute._();

  static const String api = 'https://api.aorbotreks.co.in';
  static const String api6 = 'https://api6.aorbotreks.co.in';
  static bool direct = false;

  static void _use(bool on) {
    direct = on;
    NetworkUrl.baseUrl = '${on ? api6 : api}/api/v1/';
  }

  /// Before the app starts. Never throws; at most ~1.5 s, usually ~0.1 s.
  static Future<void> choose() async {
    if (!AppPlatform.isWeb) return;
    if (const String.fromEnvironment('API_BASE_URL').isNotEmpty) return; // local test builds
    try {
      final res = await Dio(BaseOptions(
        connectTimeout: const Duration(milliseconds: 1500),
        receiveTimeout: const Duration(milliseconds: 1500),
      )).get<dynamic>('$api6/api/vendor/treks/health');
      _use(res.statusCode == 200);
    } catch (_) {
      _use(false);
    }
  }

  /// A dropped line gives no error, the request just hangs (iPhone back from the background,
  /// Wi-Fi to mobile data). A read on the direct route waits this long, then goes to api.
  static const Duration readLimit = Duration(seconds: 5);

  static bool _isNetworkFailure(DioException e) =>
      e.type == DioExceptionType.connectionError ||
      e.type == DioExceptionType.receiveTimeout ||
      e.type == DioExceptionType.connectionTimeout ||
      e.type == DioExceptionType.unknown;

  /// On every request: the current base address. On a broken direct route: back to api.
  static Interceptor interceptorFor(Dio dio) => InterceptorsWrapper(
        onRequest: (options, handler) {
          if (AppPlatform.isWeb && options.baseUrl.startsWith(direct ? api : api6)) {
            options.baseUrl = NetworkUrl.baseUrl;
          }
          if (AppPlatform.isWeb && options.method.toUpperCase() == 'GET' && options.uri.toString().startsWith(api6)) {
            options.extra['fullReceive'] = options.receiveTimeout;
            options.extra['fullConnect'] = options.connectTimeout;
            options.receiveTimeout = readLimit;
            options.connectTimeout = readLimit;
          }
          handler.next(options);
        },
        onError: (e, handler) async {
          final o = e.requestOptions;
          if (!AppPlatform.isWeb || !o.uri.toString().startsWith(api6) || !_isNetworkFailure(e)) {
            return handler.next(e);
          }
          _use(false);
          if (o.method.toUpperCase() != 'GET') return handler.next(e);
          try {
            final retry = o.copyWith(
              baseUrl: NetworkUrl.baseUrl,
              receiveTimeout: o.extra['fullReceive'] as Duration?,
              connectTimeout: o.extra['fullConnect'] as Duration?,
            );
            handler.resolve(await dio.fetch<dynamic>(retry));
          } on DioException catch (again) {
            handler.next(again);
          }
        },
      );
}
