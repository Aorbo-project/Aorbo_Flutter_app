// 3 Dec 2026: real checkout screen. Five travellers, "View all" with search, "All taxes
// included" in the pay bar, and the advance option on a Flexible trek.
import 'package:arobo_app/controller/trek_controller.dart';
import 'package:arobo_app/controller/user_controller.dart';
import 'package:arobo_app/freezed_models/booking/booking_data_model.dart';
import 'package:arobo_app/freezed_models/profile/user_profile_model.dart';
import 'package:arobo_app/freezed_models/treks/trek_detail_model.dart';
import 'package:arobo_app/screens/traveller_information_screen.dart';
import 'package:arobo_app/repository/api_result.dart';
import 'package:arobo_app/utils/fare_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:sizer/sizer.dart';

import '../responsive/screen_responsive_harness.dart';

const names = ['Asha', 'Bala', 'Charan', 'Divya', 'Eshan', 'Farah', 'Gopi', 'Hari', 'Indu', 'Jaya', 'Kiran', 'Latha', 'Mohan', 'Nisha'];

Future<void> _open(WidgetTester tester, {String policy = 'standard', int saved = 14, Size size = const Size(1080, 6000)}) async {
  tester.view.physicalSize = size; // the default is tall: the whole page is on screen
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  final trekC = Get.find<TrekController>();
  trekC.trekDetailData.value = TrekDetailData.fromJson({
    'id': 1, 'batchId': 7, 'availableSlots': 15, 'capacity': 15,
    'cancellation_policy': {'id': 99, 'title': 'Any', 'policyType': policy},
  });
  trekC.travellerDetailList.value = [];
  Get.find<UserController>().userProfileData.value = UserProfileData(
    customer: Customer(id: 1, name: 'Abhi', travelers: [
      for (var i = 0; i < saved; i++) Traveler(id: i + 1, name: names[i], age: 25, gender: 'Male'),
    ]),
  );
  await tester.pumpWidget(Sizer(builder: (_, __, ___) => GetMaterialApp(home: TravellerInformationScreen())));
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
}

Finder _boxOf(String name) => find.descendant(
      of: find.ancestor(of: find.text(name), matching: find.byType(Row)).first,
      matching: find.byType(Checkbox),
    );

void main() {
  setUp(installScreenTestEnv);
  tearDown(teardownScreenTestEnv);

  testWidgets('fourteen saved: the newest five and "View all (14)"', (tester) async {
    await _open(tester);
    for (final n in ['Nisha', 'Mohan', 'Latha', 'Kiran', 'Jaya']) {
      expect(find.text(n), findsOneWidget, reason: n);
    }
    expect(find.text('Indu'), findsNothing);
    expect(find.text('Asha'), findsNothing);
    expect(find.text('View all (14)'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('five saved: all of them, no "View all"', (tester) async {
    await _open(tester, saved: 5);
    expect(find.text('Asha'), findsOneWidget);
    expect(find.textContaining('View all'), findsNothing);
    await _close(tester);
  });

  testWidgets('View all: search, tick, Done; the old traveller joins the short list', (tester) async {
    await _open(tester);
    await tester.tap(find.text('View all (14)'));
    await _settle(tester);
    expect(find.text('All Travellers (14)'), findsOneWidget);
    expect(find.text('Done (0 selected)'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Search by name'), 'zzz');
    await _settle(tester);
    expect(find.text('No traveller with this name'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, ' ash');
    await _settle(tester);
    await tester.tap(_boxOf('Asha'));
    await _settle(tester);
    expect(find.text('Done (1 selected)'), findsOneWidget);

    await tester.tap(find.text('Done (1 selected)'));
    await _settle(tester);
    expect(find.text('All Travellers (14)'), findsNothing);
    expect(find.text('Asha'), findsOneWidget);
    expect(tester.widget<Checkbox>(_boxOf('Asha')).value, isTrue);
    expect(Get.find<TrekController>().travellerDetailList.map((t) => t.name), ['Asha']);

    // Unticked: still there, so nothing jumps away under the finger.
    await tester.tap(_boxOf('Asha'));
    await _settle(tester);
    expect(find.text('Asha'), findsOneWidget);
    expect(Get.find<TrekController>().travellerDetailList, isEmpty);
    await _close(tester);
  });

  testWidgets('a small phone with large text: the panel fits', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(tester, size: const Size(960, 1920)); // 320 x 640 dp
    await tester.ensureVisible(find.text('View all (14)'));
    await _settle(tester);
    tester.takeException(); // the page's own checks are in test/responsive
    await tester.tap(find.text('View all (14)'));
    await _settle(tester);
    expect(find.text('All Travellers (14)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('ticking a shown traveller moves no row', (tester) async {
    await _open(tester);
    final before = tester.getTopLeft(find.text('Latha'));
    await tester.tap(_boxOf('Latha'));
    await _settle(tester);
    // A ticked row's border is half a pixel thicker; the order does not change.
    expect(tester.getTopLeft(find.text('Latha')).dy, closeTo(before.dy, 3));
    await _close(tester);
  });

  // 3 Dec 2026: no city on search, Chennai picked on the trip page -> checkout showed the first city's time.
  testWidgets('the departure time is from the picked city', (tester) async {
    Map<String, dynamic> pickup(int city, String name, String time) => {
          'id': city, 'stage_name': 'boarding', 'destination': name, 'city_id': city, 'is_boarding_point': true,
          'date_time': '2026-12-18 $time', 'batch_id': 7, 'city': {'id': city, 'cityName': name},
        };
    await _open(tester);
    await _close(tester);
    final c = Get.find<TrekController>();
    c.trekDetailData.value = TrekDetailData.fromJson({
      'id': 1, 'batch_id': 7, 'available_slots': 15, 'capacity': 15,
      'trek_stages': [pickup(2, 'Vijayawada', '02:00 PM'), pickup(4, 'Chennai', '04:00 PM')],
    });
    c.selectedBoardingCityId.value = 4;
    await tester.pumpWidget(Sizer(builder: (_, __, ___) => GetMaterialApp(home: TravellerInformationScreen())));
    await _settle(tester);
    expect(find.textContaining(RegExp('0?4:00 PM')), findsWidgets);
    expect(find.textContaining(RegExp('0?2:00 PM')), findsNothing);
    await _close(tester);
  });

  group('payment options and the pay bar', () {
    BreakDownDataModel fare({num gst = 0, String policy = 'flexible'}) => BreakDownDataModel(
          baseTotal: 5250, gst: gst, platformFee: 10, finalAmount: 5260 + gst,
          cancellationPolicyType: policy, advanceAmount: 999, amountToPayNow: 1009, remainingAmount: 4251,
        );
    Future<void> setFare(WidgetTester tester, BreakDownDataModel bd) async {
      final c = Get.find<TrekController>();
      c.calculateFareResponseModel.value = ApiResult.success(CalculateFareResponseModel(breakdown: bd));
      await _settle(tester);
    }

    testWidgets("Flexible by the server's word (row 99): advance is offered and picked", (tester) async {
      await _open(tester, policy: 'flexible');
      await setFare(tester, fare());
      expect(find.text('Pay ₹1,009 now'), findsOneWidget);
      expect(find.text('Pay ₹5,260 in full'), findsOneWidget);
      expect(find.text('Advance Payment'), findsOneWidget);
      expect(find.text(FareText.taxNote), findsNothing); // the bar shows the advance

      await tester.ensureVisible(find.text('Pay ₹5,260 in full'));
      await _settle(tester);
      await tester.tap(find.text('Pay ₹5,260 in full'));
      await _settle(tester);
      expect(find.text('Advance Payment'), findsNothing);
      expect(find.text(FareText.taxNote), findsOneWidget);
      expect(Get.find<TrekController>().createOrderRequestModel.value.payFull, isTrue);
      await _close(tester);
    });

    testWidgets('Standard: no advance option; the tax line shows, but not when GST is its own row', (tester) async {
      await _open(tester);
      await setFare(tester, fare(policy: 'standard'));
      expect(find.textContaining('Pay ₹1,009 now'), findsNothing);
      expect(find.text(FareText.taxNote), findsOneWidget);
      await setFare(tester, fare(policy: 'standard', gst: 263));
      expect(find.text(FareText.taxNote), findsNothing);
      await _close(tester);
    });
  });
}
