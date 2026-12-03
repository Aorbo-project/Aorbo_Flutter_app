import 'package:intl/intl.dart';

/// Money and traveller wording for fare screens (owner, 2 Dec 2026: the fare sheet
/// showed "₹6000.00" and "(₹6000 x 1 Traveller)" on every row — too much detail).
/// Indian grouping, no ".00" on whole rupees, paise kept when there are any
/// (never rounded away: the server's figures are to the paisa).
class FareText {
  FareText._();

  static final NumberFormat _whole = NumberFormat.decimalPattern('en_IN');
  static final NumberFormat _paise = NumberFormat('#,##,##0.00', 'en_IN');

  /// 6000 → "₹6,000"; 1009.5 → "₹1,009.50"; 238.1 → "₹238.10"; null / junk → "₹0".
  static String rupees(Object? value) {
    final n = num.tryParse(value?.toString().replaceAll(',', '').trim() ?? '') ?? 0;
    final paise = (n.abs() * 100).round();
    final sign = n < 0 ? '-' : '';
    final body = paise % 100 == 0 ? _whole.format(paise ~/ 100) : _paise.format(paise / 100);
    return '$sign₹$body';
  }

  /// The small line under a total (owner, 3 Dec 2026). The same on every trek: with a GST organiser
  /// the GST is inside the price, without one there is none, so nothing more is ever added.
  /// "Includes 5% GST" would be untrue for an organiser with no GST number.
  static const String taxNote = 'All taxes included';

  /// Not shown when GST is its own row (older bookings), nor before the fare is known.
  static bool showTaxNote(Object? gstAddedOnTop, {bool fareKnown = true}) {
    final gst = num.tryParse(gstAddedOnTop?.toString().replaceAll(',', '').trim() ?? '') ?? 0;
    return fareKnown && gst <= 0;
  }

  /// The small line under "Pay now" on a flexible booking: "₹999 advance + ₹10 fee"
  /// (older bookings with GST added on top: "+ ₹290 GST & fee"; nothing added: "₹999 advance").
  static String payNowParts({required double advance, required double addedNow, required bool gstAdded}) {
    if (addedNow <= 0) return '${rupees(advance)} advance';
    return '${rupees(advance)} advance + ${rupees(addedNow)} ${gstAdded ? 'GST & fee' : 'fee'}';
  }

  /// 1 → "1 traveller"; 3 → "3 travellers".
  static String travellers(int count) => '$count traveller${count == 1 ? '' : 's'}';
}
