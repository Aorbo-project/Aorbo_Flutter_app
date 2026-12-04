// Owner, 4 Dec 2026: every amount reads "₹6,399.20" (lib/utils/fare_text.dart), never "₹ 6399.20".
import 'dart:io';

import 'package:arobo_app/utils/fare_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('one style for money', () {
    expect([FareText.rupees(6399.2), FareText.rupees(8009), FareText.rupees(1599.8)], ['₹6,399.20', '₹8,009', '₹1,599.80']);
  });
  test('no screen puts a space after ₹ or prints a raw amount after it', () {
    final bad = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (RegExp(r"""['"]₹ (\$|['"])""").hasMatch(lines[i]) || RegExp(r'₹\$\{[^}]*toStringAsFixed').hasMatch(lines[i])) bad.add('${f.path}:${i + 1}');
      }
    }
    expect(bad, isEmpty);
  });
}
