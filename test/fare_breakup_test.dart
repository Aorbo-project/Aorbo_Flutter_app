// Owner, 2 Dec 2026: the fare breakup was over-detailed and odd ("₹6000.00",
// "(₹6000 x 1 Traveller)" on every row, GST shown and shown again inside
// "Taxes & Fees"). Design A (owner's pick): fare, discounts, platform fee, one total;
// a flexible booking adds Pay now / Pay later. Everywhere a fare is shown:
// checkout sheet, checkout payment options, booking details, invoice PDF.

import 'dart:io';

import 'package:arobo_app/freezed_models/booking/booking_data_model.dart';
import 'package:arobo_app/utils/fare_text.dart';
import 'package:arobo_app/utils/total_fare_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sizer/sizer.dart';

Future<void> _pumpSheet(WidgetTester tester, BreakDownDataModel bd, {int travellers = 1, bool advance = true}) async {
  await tester.pumpWidget(
    Sizer(
      builder: (_, __, ___) => MaterialApp(
        home: Scaffold(
          body: TotalFareModal(breakDown: bd, adultCount: travellers, onClose: () {}, isPayingAdvance: advance),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('FareText', () {
    test('Indian commas, no .00 on whole rupees, paise kept', () {
      expect(FareText.rupees(6000), '₹6,000');
      expect(FareText.rupees('6000.00'), '₹6,000');
      expect(FareText.rupees(125000), '₹1,25,000');
      expect(FareText.rupees(238.1), '₹238.10');
      expect(FareText.rupees('1009.5'), '₹1,009.50');
      expect(FareText.rupees(-400), '-₹400');
      expect(FareText.rupees(null), '₹0');
    });
    test('travellers and the pay-now line', () {
      expect(FareText.travellers(1), '1 traveller');
      expect(FareText.travellers(3), '3 travellers');
      expect(FareText.payNowParts(advance: 999, addedNow: 10, gstAdded: false), '₹999 advance + ₹10 fee');
      expect(FareText.payNowParts(advance: 999, addedNow: 290, gstAdded: true), '₹999 advance + ₹290 GST & fee');
      expect(FareText.payNowParts(advance: 999, addedNow: 0, gstAdded: false), '₹999 advance');
    });
  });

  testWidgets("checkout sheet, GST inside the price: the owner's Gokarna Dandeli booking", (tester) async {
    await _pumpSheet(tester, const BreakDownDataModel(
      baseTotal: '6000.00', vendorDiscount: '400.00', gst: 0, platformFee: 10, finalAmount: '5610.00',
      cancellationPolicyType: 'flexible', advanceAmount: 999, amountToPayNow: '1009.00', remainingAmount: '4601.00',
    ));
    for (final t in ['Trek fare (1 traveller)', '₹6,000', 'Organiser discount', '-₹400', 'Platform fee', '₹10',
        'Total', '₹5,610', 'All taxes included', 'Flexible plan', 'Pay now', '₹1,009', '₹999 advance + ₹10 fee', 'Pay later', '₹4,601']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    // gone: GST row, "Taxes & Fees", "x 1 Traveller", ".00"
    expect(find.textContaining('GST'), findsNothing);
    expect(find.textContaining('Taxes &'), findsNothing);
    expect(find.textContaining(' x '), findsNothing);
    expect(find.textContaining('.00'), findsNothing);
  });

  testWidgets('an older booking with GST added on top still shows its GST once', (tester) async {
    await _pumpSheet(tester, const BreakDownDataModel(
      baseTotal: 6000, vendorDiscount: 400, gst: 280, platformFee: 10, finalAmount: 5890,
      cancellationPolicyType: 'flexible', advanceAmount: 999, amountToPayNow: 1289, remainingAmount: 4601,
    ));
    expect(find.text('GST'), findsOneWidget);
    expect(find.text('₹280'), findsOneWidget);
    expect(find.text('All taxes included'), findsNothing); // GST is its own row here
    expect(find.text('₹999 advance + ₹290 GST & fee'), findsOneWidget);
    expect(find.textContaining('Taxes'), findsNothing);
  });

  testWidgets('two travellers, paying in full: one "each" line, no pay-later box', (tester) async {
    await _pumpSheet(tester, const BreakDownDataModel(
      baseTotal: 12000, platformFee: 10, finalAmount: 12010, cancellationPolicyType: 'standard',
    ), travellers: 2, advance: false);
    expect(find.text('Trek fare (2 travellers)'), findsOneWidget);
    expect(find.text('₹6,000 each'), findsOneWidget);
    expect(find.text('₹12,010'), findsOneWidget);
    expect(find.text('Pay later'), findsNothing);
  });

  test('"All taxes included": same on every trek, hidden when GST is added on top or the fare is not known', () {
    expect(FareText.showTaxNote(0), isTrue);
    expect(FareText.showTaxNote('0.00'), isTrue);
    expect(FareText.showTaxNote(null), isTrue);
    expect(FareText.showTaxNote('380.00'), isFalse);
    expect(FareText.showTaxNote(0, fareKnown: false), isFalse);
    for (final p in ['lib/utils/total_fare_modal.dart', 'lib/screens/booking_upcoming_screen.dart', 'lib/screens/traveller_information_screen.dart']) {
      expect(File(p).readAsStringSync().contains('FareText.taxNote'), isTrue, reason: p);
    }
    // Never "includes 5% GST": untrue for an organiser with no GST number.
    expect(FareText.taxNote.contains('GST'), isFalse);
  });

  test('no other fare screen keeps the old over-detailed rows', () {
    String read(String p) => File(p).readAsStringSync();
    final details = read('lib/screens/booking_upcoming_screen.dart');
    final pdf = read('lib/services/invoice_pdf_service.dart');
    final checkout = read('lib/screens/traveller_information_screen.dart');
    for (final src in [details, pdf]) {
      for (final old in ["'Original Base Fare'", "'Final Base Fare'", "'Base Fare / Person'", "'GST (5%)'", "'Coupon ID'", "'Traveler Count'"]) {
        expect(src.contains(old), isFalse, reason: old);
      }
      expect(src.contains('FareText.rupees('), isTrue);
    }
    expect(details.contains("_financeGroupHeader('Taxes & Fees')"), isFalse);
    expect(checkout.contains('Advance\','), isFalse);
    expect(checkout.contains("'Pay \$advanceText now'"), isTrue);
    expect(read('lib/utils/total_fare_modal.dart').contains(' x \$adultCount'), isFalse);
  });
}
