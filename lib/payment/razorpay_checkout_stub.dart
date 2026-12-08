import 'package:razorpay_flutter/razorpay_flutter.dart';

/// Only the web app calls this (the installed apps use the plugin).
Future<void> openWebCheckout(
  Map<String, dynamic> options, {
  required void Function(PaymentSuccessResponse) onSuccess,
  required void Function(PaymentFailureResponse) onFailure,
}) async {
  throw UnsupportedError('Web checkout is only for the web app');
}
