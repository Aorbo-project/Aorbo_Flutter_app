// The phone's own width when the web app runs on a touch phone, else null.
//
// Owner, 9 Dec 2026: a phone's Chrome can report a desktop-wide page (per-site
// "Desktop site" or zoom); the app then drew a small phone column with grey sides.
// web/index.html decides "touch phone" from the device and sets
// window.aorboPhoneWidth; AppViewport then fills the screen with a canvas of this
// width (planViewport fillWidthAt). The installed apps always get null.

export 'web_phone_width_stub.dart' if (dart.library.js_interop) 'web_phone_width_web.dart';
