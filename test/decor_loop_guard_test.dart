import 'dart:io';

import 'package:arobo_app/platform/decor_loop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 1 Jan 2027: an endless decoration redraws the whole browser screen on every frame and
/// made the web app stick on iPhones. New ones must use decorRepeat (still on the web).
void main() {
  // Loading / busy signs: they leave the screen by themselves.
  const allowed = {
    'lib/platform/decor_loop.dart',
    'lib/widgets/app_shimmer.dart',
    'lib/screens/chatboat_screen.dart', // "typing" dots
    'lib/screens/rate_review_screen.dart', // mark shown while sending
    'lib/utils/dashboard_header_scene.dart', // not used by any screen
  };

  test('no screen starts an endless animation with repeat()', () {
    final found = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') || allowed.contains(path)) continue;
      for (final (i, line) in f.readAsLinesSync().indexed) {
        final code = line.trimLeft();
        if (!code.startsWith('//') && RegExp(r'\.repeat\(').hasMatch(code)) found.add('$path:${i + 1}');
      }
    }
    expect(found, isEmpty, reason: 'use decorRepeat (lib/platform/decor_loop.dart)');
  });

  testWidgets('web: at rest, nothing scheduled; installed app: moves', (tester) async {
    final c = AnimationController(vsync: tester, duration: const Duration(seconds: 1));
    c.decorRepeat(isWeb: true, rest: 0.5);
    expect(c.isAnimating, isFalse);
    expect(c.value, 0.5);
    c.decorRepeat(isWeb: false);
    expect(c.isAnimating, isTrue);
    c.dispose();
  });
}
