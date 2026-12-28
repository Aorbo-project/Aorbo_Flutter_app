import 'dart:io';
import 'dart:typed_data';

import 'package:arobo_app/repository/direct_route.dart';
import 'package:arobo_app/security/security_config.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers like the server, or fails, per host. Records what really went out.
class _Net implements HttpClientAdapter {
  final sent = <String>[];
  final bodies = <String>[];
  Object? api6Error;
  int apiStatus = 200;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    sent.add('${o.method} ${o.uri.host}${o.uri.path}');
    final bytes = <int>[];
    if (body != null) {
      await for (final b in body) {
        bytes.addAll(b);
      }
    }
    bodies.add(String.fromCharCodes(bytes));
    if (o.uri.host.startsWith('api6') && api6Error != null) {
      final e = api6Error!;
      if (e is DioExceptionType) throw DioException(requestOptions: o, type: e);
      throw e;
    }
    return ResponseBody.fromString('{"success":true}', o.uri.host.startsWith('api6') ? 200 : apiStatus,
        headers: {'content-type': ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Net net;
  late DateTime clock;
  late int probes;
  late bool answers;
  late DirectRoute route;
  late Dio dio;

  setUp(() {
    SecurityConfig.overrideForTest(directRoute: true);
    net = _Net();
    clock = DateTime(2026, 12, 28, 10);
    probes = 0;
    answers = true;
    route = DirectRoute(now: () => clock, probe: () async {
      probes++;
      return answers;
    });
    dio = Dio(BaseOptions(baseUrl: '${DirectRoute.api}/api/v1/', connectTimeout: const Duration(seconds: 20)))
      ..httpClientAdapter = net;
    dio.interceptors.add(route.interceptorFor(dio));
  });
  tearDown(() => SecurityConfig.overrideForTest(directRoute: true));

  Future<void> goDirect() async {
    await route.check(dio);
    expect(route.isDirect, isTrue);
  }

  const noRoute = SocketException('Connection failed', osError: OSError('Network is unreachable', 101));
  const broken = SocketException('Read failed', osError: OSError('Connection reset by peer', 104));

  test('the first request does not wait for the test; later ones use the fast address', () async {
    await dio.get('treks');
    await dio.get('treks');
    expect(net.sent, ['GET api.aorbotreks.co.in/api/v1/treks', 'GET api6.aorbotreks.co.in/api/v1/treks']);
  });

  test('a phone without IPv6 stays on the normal address and is tested again only after a while', () async {
    answers = false;
    await dio.get('a');
    await dio.get('b');
    expect(probes, 1);
    clock = clock.add(DirectRoute.recheckAfter);
    await dio.get('c');
    expect(probes, 2);
    expect(net.sent.every((s) => s.contains(' api.')), isTrue);
  });

  test('IPv6 lost: the read is sent again on the normal address and the app stays there', () async {
    await goDirect();
    net.api6Error = broken;
    expect((await dio.get('treks')).statusCode, 200);
    expect(route.isDirect, isFalse);
    net.sent.clear();
    await dio.get('treks');
    expect(net.sent, ['GET api.aorbotreks.co.in/api/v1/treks']);
  });

  test('a save that may have reached the server is NEVER sent twice', () async {
    for (final e in <Object>[broken, DioExceptionType.receiveTimeout, DioExceptionType.sendTimeout,
        const HttpException('Connection closed before full header was received')]) {
      net = _Net();
      dio.httpClientAdapter = net;
      clock = clock.add(DirectRoute.recheckAfter);
      await goDirect();
      net.api6Error = e;
      await expectLater(dio.post('bookings/create-order', data: {'x': 1}), throwsA(isA<DioException>()));
      expect(net.sent, hasLength(1), reason: '$e');
      expect(route.isDirect, isFalse, reason: '$e');
    }
  });

  test('a save that never got a connection is sent once more, with the same body', () async {
    for (final e in <Object>[noRoute, const SocketException("Failed host lookup: 'api6'"), DioExceptionType.connectionTimeout]) {
      net = _Net();
      dio.httpClientAdapter = net;
      clock = clock.add(DirectRoute.recheckAfter);
      await goDirect();
      net.api6Error = e;
      expect((await dio.post('bookings', data: {'x': 1})).statusCode, 200);
      expect(net.sent, ['POST api6.aorbotreks.co.in/api/v1/bookings', 'POST api.aorbotreks.co.in/api/v1/bookings']);
      expect(net.bodies.last, '{"x":1}');
    }
  });

  test('a photo upload is sent again whole', () async {
    await goDirect();
    net.api6Error = noRoute;
    final form = FormData.fromMap({'f': MultipartFile.fromString('photo-bytes', filename: 'a.jpg')});
    expect((await dio.post('upload', data: form)).statusCode, 200);
    expect(net.bodies.last, contains('photo-bytes'));
  });

  test("the server's own answer is never an outage", () async {
    await goDirect();
    net.api6Error = null;
    dio.httpClientAdapter = _Status(409);
    await expectLater(dio.get('x'), throwsA(isA<DioException>()));
    expect(route.isDirect, isTrue);
  });

  test('an error answer after going back still reaches the app (401 = sign in again)', () async {
    await goDirect();
    net.api6Error = noRoute;
    net.apiStatus = 401;
    await expectLater(dio.get('x'),
        throwsA(isA<DioException>().having((e) => e.response?.statusCode, 'status', 401)));
  });

  test('the remote switch turns it off at once', () async {
    await goDirect();
    SecurityConfig.overrideForTest(directRoute: false);
    await dio.get('x');
    expect(net.sent, ['GET api.aorbotreks.co.in/api/v1/x']);
  });

  test('other addresses are left alone', () async {
    await goDirect();
    await dio.get('https://aorbotreks.com/x.json');
    expect(net.sent, ['GET aorbotreks.com/x.json']);
  });

  test('the fast address gets a short connect wait, the normal one its own', () async {
    await goDirect();
    Duration? seen;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
      seen = o.connectTimeout;
      h.next(o);
    }));
    await dio.get('x');
    expect(seen, DirectRoute.directConnectTimeout);
  });
}

class _Status implements HttpClientAdapter {
  _Status(this.code);
  final int code;
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? b, Future<void>? c) async =>
      ResponseBody.fromString('{}', code, headers: {'content-type': ['application/json']});
  @override
  void close({bool force = false}) {}
}
