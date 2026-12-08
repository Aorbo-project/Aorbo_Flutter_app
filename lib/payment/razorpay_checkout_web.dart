import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:web/web.dart' as web;

const _checkoutJs = 'https://checkout.razorpay.com/v1/checkout.js';
Future<void>? _loading;

/// Loads Razorpay's checkout script once.
Future<void> _loadScript() {
  if (globalContext.has('Razorpay')) return Future.value();
  return _loading ??= () {
    final done = Completer<void>();
    final script = web.HTMLScriptElement()
      ..src = _checkoutJs
      ..async = true;
    script.onload = ((web.Event _) => done.complete()).toJS;
    script.onerror = ((web.Event _) {
      _loading = null; // the next tap tries again
      if (!done.isCompleted) done.completeError(StateError('checkout.js did not load'));
    }).toJS;
    web.document.head!.append(script);
    return done.future;
  }();
}

/// Opens Razorpay's checkout in the page. Exactly one of the two callbacks runs
/// (closing the window counts as cancelled, like the app's plugin).
Future<void> openWebCheckout(
  Map<String, dynamic> options, {
  required void Function(PaymentSuccessResponse) onSuccess,
  required void Function(PaymentFailureResponse) onFailure,
}) async {
  try {
    await _loadScript();
  } catch (_) {
    onFailure(PaymentFailureResponse(Razorpay.NETWORK_ERROR, 'Could not open the payment page.', null));
    return;
  }

  var settled = false;
  void fail(int code, String message, Map<dynamic, dynamic>? body) {
    if (settled) return;
    settled = true;
    onFailure(PaymentFailureResponse(code, message, body));
  }

  final jsOptions = (jsonDecode(jsonEncode(options)) as Object).jsify() as JSObject;
  jsOptions['handler'] = ((JSObject r) {
    if (settled) return;
    settled = true;
    final m = (r.dartify() as Map?) ?? const {};
    onSuccess(PaymentSuccessResponse(
      m['razorpay_payment_id']?.toString(),
      m['razorpay_order_id']?.toString(),
      m['razorpay_signature']?.toString(),
      m.map((k, v) => MapEntry(k.toString(), v)),
    ));
  }).toJS;
  final modal = (JSObject()..['ondismiss'] = (() {
    fail(Razorpay.PAYMENT_CANCELLED, 'Payment cancelled', null);
  }).toJS);
  // Keep any modal settings the caller sent.
  final given = options['modal'];
  if (given is Map) {
    given.forEach((k, v) => modal[k.toString()] = (v as Object?)?.jsify());
  }
  jsOptions['modal'] = modal;

  final ctor = globalContext['Razorpay'] as JSFunction;
  late final JSObject rzp;
  rzp = ctor.callAsConstructor<JSObject>(jsOptions);
  rzp.callMethod('on'.toJS, 'payment.failed'.toJS, ((JSObject r) {
    final m = (r.dartify() as Map?) ?? const {};
    final err = (m['error'] as Map?) ?? const {};
    // Like the app's plugin: a failed attempt closes the window and is reported once;
    // the screen then checks the real status with the server and offers Retry.
    fail(Razorpay.NETWORK_ERROR, err['description']?.toString() ?? 'Payment failed', m);
    rzp.callMethod('close'.toJS);
  }).toJS);
  rzp.callMethod('open'.toJS);
}
