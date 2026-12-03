// 3 Dec 2026: the advance option was hidden on a server whose Flexible policy is not row 5.
import 'dart:io';

import 'package:arobo_app/freezed_models/treks/trek_detail_model.dart';
import 'package:arobo_app/utils/flexible_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("the server's word decides, whatever the row number", () {
    expect(isFlexiblePolicy(const CancellationPolicy(id: 2, policyType: 'flexible')), isTrue);
    expect(isFlexiblePolicy(const CancellationPolicy(id: 5, policyType: 'Flexible ')), isTrue);
    expect(isFlexiblePolicy(const CancellationPolicy(id: 5, policyType: 'standard')), isFalse);
  });

  test('no word sent (an older saved trek): row 5, as before; no policy: not Flexible', () {
    expect(isFlexiblePolicy(const CancellationPolicy(id: 5)), isTrue);
    expect(isFlexiblePolicy(const CancellationPolicy(id: 6)), isFalse);
    expect(isFlexiblePolicy(null), isFalse);
  });

  test('read from the real server field', () {
    expect(isFlexiblePolicy(CancellationPolicy.fromJson({'id': 9, 'policyType': 'flexible'})), isTrue);
  });

  test('no screen checks the row number any more', () {
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart') || f.path.endsWith('flexible_policy.dart')) continue;
      expect(RegExp(r'olicy\??\.id == 5').hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
    }
  });
}
