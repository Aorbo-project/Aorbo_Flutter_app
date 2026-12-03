import 'package:arobo_app/utils/traveller_selection_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Traveller selection count', () {
    test('keeps the higher required count when selected travellers are fewer', () {
      expect(
        resolveRequiredTravelerCount(
          currentRequiredCount: 2,
          selectedCount: 1,
        ),
        2,
      );
    });

    test('raises the count when the selected travellers exceed the current requirement', () {
      expect(
        resolveRequiredTravelerCount(
          currentRequiredCount: 2,
          selectedCount: 3,
        ),
        3,
      );
    });
  });

  // Owner, 3 Dec 2026: 15 saved travellers made the checkout too long.
  group('short traveller list', () {
    int? id(int t) => t;
    final all = [for (var i = 1; i <= 15; i++) i];

    test('the newest five, whatever order the server sends', () {
      expect(shortTravellerList(all, idOf: id, keep: {}), [15, 14, 13, 12, 11]);
      expect(shortTravellerList(all.reversed.toList(), idOf: id, keep: {}), [15, 14, 13, 12, 11]);
    });
    test('five or fewer: all of them', () {
      expect(shortTravellerList([1, 2, 3], idOf: id, keep: {}), [3, 2, 1]);
      expect(shortTravellerList(<int>[], idOf: id, keep: {}), isEmpty);
    });
    test('a ticked older one is always shown, and ticking a shown row moves nothing', () {
      expect(shortTravellerList(all, idOf: id, keep: {2}), [15, 14, 13, 12, 2]);
      expect(shortTravellerList(all, idOf: id, keep: {12}), [15, 14, 13, 12, 11]);
    });
    test('more than five ticked: all ticked are shown', () {
      expect(shortTravellerList(all, idOf: id, keep: {1, 2, 3, 4, 5, 6, 7}), [7, 6, 5, 4, 3, 2, 1]);
    });
    test('search by any part of the name', () {
      final names = ['vinay', 'Sunil', 'E2E Primary'];
      expect(searchTravellers(names, ' prim ', nameOf: (n) => n), ['E2E Primary']);
      expect(searchTravellers(names, 'NI', nameOf: (n) => n), ['Sunil']);
      expect(searchTravellers(names, '', nameOf: (n) => n), names);
      expect(searchTravellers(names, 'zz', nameOf: (n) => n), isEmpty);
    });
  });
}
