import 'package:flutter/material.dart';

import 'dashboard_header_theme.dart';

/// Readable colours on the home header (owner, 3 Dec 2026: the winter sky is dark, and the
/// black logo, heading and status icons disappeared on it). One rule for every theme, also the
/// ones the server sends: look at the sky behind each thing and take the colour that reads better.
/// Logo: yellow on a dark sky, black on a light one (owner's brand rule, 25 Nov 2026).
class HeaderInk {
  HeaderInk(this.theme);

  final DashboardHeaderTheme theme;

  static const logoYellow = Color(0xFFFFD40D);

  // Where each thing sits in the header, as a part of its height.
  static const statusBarAt = 0.03;
  static const logoAt = 0.13;
  static const taglineAt = 0.26;

  /// The sky's colour at a height (0 = top). The sky moves between two sets of colours:
  /// this is the middle of the two.
  Color skyAt(double f) {
    for (final l in theme.scene.layers) {
      if (l.type != 'sky' || l.colors.isEmpty) continue;
      final b = l.colorsB.isEmpty ? l.colors : l.colorsB;
      final cols = [for (var i = 0; i < l.colors.length; i++) Color.lerp(l.colors[i], b[i % b.length], 0.5)!];
      if (cols.length == 1) return cols.first;
      final x = f.clamp(0.0, 1.0) * (cols.length - 1);
      final i = x.floor().clamp(0, cols.length - 2);
      return Color.lerp(cols[i], cols[i + 1], x - i)!;
    }
    return theme.gradientColors.first;
  }

  /// WCAG contrast, 1 (same) to 21 (black on white).
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  /// White reads better than the theme's own dark ink here.
  bool darkAt(double f) => contrast(Colors.white, skyAt(f)) > contrast(theme.ink, skyAt(f));

  Color get tagline => darkAt(taglineAt) ? Colors.white : theme.ink;
  Color get help => darkAt(logoAt) ? Colors.white : theme.ink;

  /// Null = the logo's own black.
  Color? get logo => contrast(logoYellow, skyAt(logoAt)) > contrast(theme.ink, skyAt(logoAt)) ? logoYellow : null;

  Brightness get statusBarIcons => darkAt(statusBarAt) ? Brightness.light : Brightness.dark;
}
