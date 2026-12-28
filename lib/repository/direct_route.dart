import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'package:arobo_app/repository/app_env.dart';
import 'package:arobo_app/security/security_config.dart';

/// Speed (owner, 20 Dec 2026). Cloudflare's free plan sends Indian users abroad (USA / Europe /
/// Singapore), so each request took ~1 s; our server answers straight over IPv6 in ~0.2 s.
/// api6 = the same server, IPv6 only, not through Cloudflare. The web app does the same.
///
/// Every request starts on the normal address. A small test in the background moves us to api6 when
/// it answers, and is repeated at most every [recheckAfter] while it does not (Wi-Fi <-> mobile data).
/// If api6 breaks later we go back at once. A read is sent again. A save is sent again only when the
/// phone never reached the server, so a booking or payment can never be made twice.
///
/// Remote switch: Firebase Remote Config `api_direct_route_enabled` (SecurityConfig).
class DirectRoute {
  DirectRoute({Future<bool> Function()? probe, DateTime Function()? now})
      : _probeOverride = probe,
        _now = now ?? DateTime.now;

  static final DirectRoute instance = DirectRoute();

  static const String api = 'https://api.aorbotreks.co.in';
  static const String api6 = 'https://api6.aorbotreks.co.in';
  static const Duration recheckAfter = Duration(minutes: 3);
  static const Duration _probeTimeout = Duration(seconds: 2);

  /// On api6 a phone that lost IPv6 must not wait the usual 20 s to find out.
  static const Duration directConnectTimeout = Duration(seconds: 4);

  final Future<bool> Function()? _probeOverride;
  final DateTime Function() _now;

  bool _direct = false;
  DateTime? _lastProbe;
  Future<void>? _probing;

  @visibleForTesting
  bool get isDirect => _direct;

  /// A local / test server set in AppEnv is never swapped for the live one.
  bool get _allowed => SecurityConfig.directRouteEnabled && AppEnv().apiBaseUrl == api;

  /// Test api6 in the background when it is time. Never throws, never blocks a request.
  Future<void> check(Dio client) {
    if (!_allowed || _direct) return Future.value();
    if (_probing != null) return _probing!;
    final last = _lastProbe;
    if (last != null && _now().difference(last) < recheckAfter) return Future.value();
    _lastProbe = _now();
    return _probing = _runProbe(client).whenComplete(() => _probing = null);
  }

  Future<void> _runProbe(Dio client) async {
    try {
      _direct = await (_probeOverride ?? () => _askServer(client))();
    } catch (_) {
      _direct = false;
    }
  }

  /// Uses the app's own client (same pinned certificates), so "it answers" means the app can use it.
  Future<bool> _askServer(Dio client) async {
    final res = await _plain(client).get<dynamic>(
      '$api6/api/vendor/treks/health',
      options: Options(sendTimeout: _probeTimeout, receiveTimeout: _probeTimeout),
    );
    return res.statusCode == 200;
  }

  /// Same connection layer, none of the app's interceptors.
  static Dio _plain(Dio client) =>
      Dio(BaseOptions(connectTimeout: _probeTimeout))..httpClientAdapter = client.httpClientAdapter;

  /// The phone never got a connection, so the server cannot have seen the request.
  static bool _neverConnected(DioException e) {
    if (e.type == DioExceptionType.connectionTimeout) return true;
    final cause = e.error;
    return cause is SocketException &&
        (cause.message.startsWith('Failed host lookup') || cause.message.startsWith('Connection failed'));
  }

  static bool _isNetworkFailure(DioException e) =>
      e.type == DioExceptionType.connectionTimeout ||
      e.type == DioExceptionType.connectionError ||
      e.type == DioExceptionType.receiveTimeout ||
      e.type == DioExceptionType.sendTimeout ||
      (e.type == DioExceptionType.unknown && (e.error is IOException));

  /// Add this FIRST, so a request saved here is not reported as an error or shown to the customer.
  Interceptor interceptorFor(Dio client) => InterceptorsWrapper(
        onRequest: (options, handler) {
          if (_direct && _allowed && options.baseUrl.startsWith('$api/')) {
            options.baseUrl = options.baseUrl.replaceFirst(api, api6);
            options.connectTimeout = directConnectTimeout;
          } else if (!(_direct && _allowed) && options.baseUrl.startsWith('$api6/')) {
            options.baseUrl = options.baseUrl.replaceFirst(api6, api); // a replayed request
          }
          unawaited(check(client));
          handler.next(options);
        },
        onError: (e, handler) async {
          final o = e.requestOptions;
          if (!o.uri.toString().startsWith('$api6/') || !_isNetworkFailure(e)) return handler.next(e);
          _direct = false;
          _lastProbe = _now();
          final read = o.method.toUpperCase() == 'GET';
          // A read that got no answer for the full wait is not sent again: the customer waited enough.
          final sendAgain = _neverConnected(e) || (read && e.type != DioExceptionType.receiveTimeout);
          if (!sendAgain) return handler.next(e);
          try {
            final data = o.data;
            final again = o.copyWith(
              baseUrl: o.baseUrl.replaceFirst(api6, api),
              connectTimeout: client.options.connectTimeout,
              data: data is FormData ? data.clone() : data,
            );
            handler.resolve(await _plain(client).fetch<dynamic>(again));
          } on DioException catch (second) {
            handler.next(second);
          }
        },
      );
}
