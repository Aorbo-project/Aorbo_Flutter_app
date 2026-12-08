// The web app's payment window (8 Dec 2026). The installed apps use the razorpay_flutter
// plugin; a browser has no plugin, so it opens Razorpay's own website checkout
// (checkout.razorpay.com) with the SAME options the app sends: the order the server
// created, the key the server sent. The result goes to the same handlers, and the
// server checks it the same way (verify-payment + the webhook), so nothing about money
// differs between the app and the web app.
export 'razorpay_checkout_stub.dart' if (dart.library.js_interop) 'razorpay_checkout_web.dart';
