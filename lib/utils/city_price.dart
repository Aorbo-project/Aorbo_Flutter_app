// A price for each pickup city (owner, 4 Dec 2026). The server decides every price: this only reads what it
// sends (Backend utils/cityPrice.js -> `city_prices` on the trip). Empty = one price for every city.
import 'package:flutter/foundation.dart';

import '../freezed_models/treks/trek_detail_model.dart' show TrekDetailData, CityPrice;
import 'trek_discount.dart';

/// The city list on the trip page: closed until tapped.
final cityListOpen = ValueNotifier<bool>(false);

List<CityPrice> cityPricesOf(TrekDetailData t) =>
    (t.cityPrices ?? const []).where((c) => c.cityId != null && (c.price ?? 0) > 0).toList();

/// What one person pays from this city, after the organiser's discount; null when the city has no price.
num? cityPriceFor(TrekDetailData t, int? cityId) {
  for (final c in cityPricesOf(t)) {
    if (c.cityId == cityId) return discountedCityPrice(t, c.price!);
  }
  return null;
}

num discountedCityPrice(TrekDetailData t, num price) => trekDiscountedPrice(
      basePrice: price, hasDiscount: t.hasDiscount, discountType: t.discountType, discountValue: t.discountValue,
    ).price;

/// "From": the lowest of the cities; null when the trip has one price.
num? lowestCityPrice(TrekDetailData t) {
  final list = cityPricesOf(t).map((c) => discountedCityPrice(t, c.price!)).toList();
  return list.isEmpty ? null : list.reduce((a, b) => a < b ? a : b);
}
