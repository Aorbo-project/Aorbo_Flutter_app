import 'package:flutter/animation.dart';

import 'app_platform.dart';

/// Decoration that moves for ever (a breathing logo, a pulsing dot, a light sweep).
///
/// 1 Jan 2027 (customers, mostly on iPhone: "the app gets stuck for a few seconds"): in a
/// browser any such loop makes the WHOLE screen be drawn again on every frame, even when the
/// customer does nothing (728 redraws in 5 s on the sign-in screen). So the web app shows
/// these at rest; the installed apps move as before.
///
/// Use this for decoration. `repeat()` itself is only for something that ends by itself, like
/// a loading sign (test/decor_loop_guard_test.dart lists those).
extension DecorLoop on AnimationController {
  void decorRepeat({bool reverse = false, double rest = 0.5, bool? isWeb}) {
    if (isWeb ?? AppPlatform.isWeb) {
      value = rest;
      return;
    }
    repeat(reverse: reverse);
  }
}
