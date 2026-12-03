// Owner, 3 Dec 2026: on the winter header the black logo, heading and status icons could not be read.
import 'dart:io';

import 'package:arobo_app/utils/dashboard_header_theme.dart';
import 'package:arobo_app/utils/header_ink.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final themes = [DashboardHeaderTheme.classic, ...DashboardHeaderTheme.allSeasonal];

  test('every theme: the heading and the logo read on their sky', () {
    for (final t in themes) {
      final ink = HeaderInk(t);
      final heading = HeaderInk.contrast(ink.tagline, ink.skyAt(HeaderInk.taglineAt));
      final logo = HeaderInk.contrast(ink.logo ?? t.ink, ink.skyAt(HeaderInk.logoAt));
      expect(heading, greaterThanOrEqualTo(3.5), reason: '${t.id} heading $heading');
      expect(logo, greaterThanOrEqualTo(3.5), reason: '${t.id} logo $logo');
    }
  });

  test("the live winter theme (the server's colours): yellow logo, white heading, light status icons", () {
    final t = DashboardHeaderTheme.fromJson({
      'id': 'winter-live', 'tagline': 'Snow Summits Await with', 'gradient': ['#D6E6F5', '#FFFFFF'],
      'layers': [
        {'type': 'sky', 'colors': ['#0F2A44', '#27496D', '#DCEBFA'], 'colorsB': ['#091A2E', '#1A3A5C', '#CFE4F7'], 'interval': 14},
      ],
    });
    final ink = HeaderInk(t);
    expect(ink.logo, HeaderInk.logoYellow);
    expect(ink.tagline, Colors.white);
    expect(ink.help, Colors.white);
    expect(ink.statusBarIcons, Brightness.light);
    expect(HeaderInk.contrast(t.ink, ink.skyAt(HeaderInk.taglineAt)), lessThan(3), reason: 'the old black heading');
  });

  test('a light sky keeps the black logo and dark heading', () {
    final ink = HeaderInk(DashboardHeaderTheme.classic);
    expect(ink.logo, isNull);
    expect(ink.tagline, DashboardHeaderTheme.classic.ink);
    expect(ink.statusBarIcons, Brightness.dark);
  });

  test('no sky sent: the header colour decides; nothing crashes', () {
    final t = DashboardHeaderTheme.fromJson({'id': 'x', 'gradient': ['#101010', '#FFFFFF'], 'layers': []});
    expect(HeaderInk(t).tagline, Colors.white);
  });

  test('the home header uses it (no fixed black left)', () {
    final src = File('lib/screens/dashboard_widget.dart').readAsStringSync();
    final header = src.substring(src.indexOf('Widget _buildHeader('), src.indexOf('Widget _buildSecurePaymentBanner('));
    expect(header.contains('color: ht.ink'), isFalse);
    expect(header.contains('ht.ink,'), isFalse);
    expect('color: ink.logo'.allMatches(header).length, 2);
    expect(src.contains('HeaderInk(_themeC.theme.value).statusBarIcons'), isTrue);
  });
}
