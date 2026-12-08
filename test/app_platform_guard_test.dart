// The web app (8 Dec 2026) runs the same code in a browser, where `Platform.isAndroid`
// throws and Crashlytics has no implementation. Only lib/platform/app_platform.dart may
// read `Platform.is...`, and only lib/services/crash_log.dart may touch
// `FirebaseCrashlytics.instance`; everything else goes through them.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Iterable<File> _dartFiles() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'));

String _rel(File f) => f.path.replaceAll(r'\', '/');

List<String> _offenders(RegExp pattern, String allowed) {
  final out = <String>[];
  for (final f in _dartFiles()) {
    if (_rel(f).endsWith(allowed)) continue;
    final lines = f.readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      final code = lines[i].split('//').first;
      if (pattern.hasMatch(code)) out.add('${_rel(f)}:${i + 1}: ${lines[i].trim()}');
    }
  }
  return out;
}

void main() {
  test('only AppPlatform reads dart:io Platform.is...', () {
    expect(_offenders(RegExp(r'\bPlatform\.(is[A-Z]\w*|operatingSystem)\b'), 'lib/platform/app_platform.dart'), isEmpty);
  });

  test('only CrashLog touches FirebaseCrashlytics.instance', () {
    expect(_offenders(RegExp(r'\bFirebaseCrashlytics\.instance\b'), 'lib/services/crash_log.dart'), isEmpty);
  });
}
