import 'package:flutter/material.dart';
import 'package:flutter_touch_ripple/flutter_touch_ripple.dart';

import 'package:arobo_app/platform/app_platform.dart';

/// The installed apps keep flutter_touch_ripple's tap effect; the web app uses
/// Flutter's own InkWell, because that package reads dart:io `Platform` and
/// fails to draw in a browser (the home screen's From / To boxes, 8 Dec 2026).
class AppTouchRipple extends StatelessWidget {
  const AppTouchRipple({super.key, required this.rippleColor, required this.onTap, required this.child});

  final Color rippleColor;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!AppPlatform.isWeb) {
      return TouchRipple(rippleColor: rippleColor, onTap: onTap, child: child);
    }
    return Material(
      type: MaterialType.transparency,
      child: InkWell(onTap: onTap, splashColor: rippleColor, highlightColor: rippleColor, child: child),
    );
  }
}
