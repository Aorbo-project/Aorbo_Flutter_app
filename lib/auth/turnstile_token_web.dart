import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'turnstile_token.dart';

Future<String?> fetchTurnstileTokenImpl({
  required String siteKey,
  required String action,
}) async {
  final host = web.window.location.hostname;
  if (!shouldRequestTurnstile(isWeb: true, siteKey: siteKey, host: host)) {
    return null;
  }
  final fn = globalContext.getProperty<JSAny?>('aorboTurnstileToken'.toJS);
  if (fn == null || !fn.isA<JSFunction>()) {
    throw const TurnstileRequiredException();
  }
  final promise = (fn as JSFunction).callAsFunction(null, siteKey.toJS, action.toJS);
  if (promise == null || !promise.isA<JSPromise>()) {
    throw const TurnstileRequiredException();
  }
  final result = await (promise as JSPromise<JSAny?>).toDart;
  final token = result != null && result.isA<JSString>() ? (result as JSString).toDart.trim() : '';
  if (token.isEmpty) {
    throw const TurnstileRequiredException();
  }
  return token;
}
