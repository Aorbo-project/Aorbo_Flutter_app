// A price for each pickup city (owner, 4 Dec 2026): the real trip page, checkout and cards.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:arobo_app/controller/trek_controller.dart';
import 'package:arobo_app/controller/user_controller.dart';
import 'package:arobo_app/controller/dashboard_controller.dart';
import 'package:arobo_app/freezed_models/booking/booking_history_model.dart' as bh;
import 'package:arobo_app/screens/booking_upcoming_screen.dart';
import 'package:arobo_app/freezed_models/booking/booking_data_model.dart';
import 'package:arobo_app/freezed_models/profile/user_profile_model.dart';
import 'package:arobo_app/freezed_models/treks/trek_detail_model.dart';
import 'package:arobo_app/repository/api_result.dart';
import 'package:arobo_app/repository/repository.dart';
import 'package:dio/dio.dart' as dio;
import 'package:arobo_app/screens/traveller_information_screen.dart';
import 'package:arobo_app/screens/trek_details_screen.dart';
import 'package:arobo_app/services/analytics_service.dart';
import 'package:arobo_app/utils/city_price.dart';
import 'package:arobo_app/widgets/trek_card_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:sizer/sizer.dart';

import '../responsive/screen_responsive_harness.dart';

final out = Platform.environment['CITY_PRICE_SHOTS'] ?? '';
final key = GlobalKey();
const prices = {1: 7199, 2: 7699, 3: 7499, 4: 8199};

Map<String, dynamic> stage(int id, int city, String name, String place, String time, {bool pickup = true, String? means = 'Bus'}) => {
      'id': id, 'stage_name': pickup ? 'boarding' : 'return', 'destination': place, 'city_id': city, 'is_boarding_point': pickup,
      'date_time': time, 'means_of_transport': means, 'batch_id': 7, 'city': {'id': city, 'cityName': name},
    };

/// What the server sends for this city (null = no city: every pickup, the lowest price). Backend applyCityPrice.
Map<String, dynamic> tripJson(int? city) => {
      'city_prices': [for (final e in [[1, 'Hyderabad'], [3, 'Bangalore'], [2, 'Vijayawada'], [4, 'Chennai']]) {'city_id': e[0], 'city': e[1], 'price': prices[e[0]]}],
      'id': 1, 'batch_id': 7, 'title': 'Gokarna and Dandeli weekend', 'duration': '3D/2N',
      'duration_days': 3, 'duration_nights': 2, 'base_price': '${prices[city] ?? 7199}.00', 'available_slots': 15,
      'capacity': 20, 'start_date': '2026-12-18', 'end_date': '2026-12-21', 'destinationData': {'id': 3, 'name': 'Gokarna'},
      'vendor': {'id': 9, 'business_name': 'Sample Organiser'},
      'cancellation_policy': {'id': 1, 'title': 'Standard Cancellation Policy', 'policyType': 'standard'},
      'trek_stages': [
        for (final p in [stage(1, 2, 'Vijayawada', 'Benz Circle', '2026-12-18 02:00 PM'), stage(2, 4, 'Chennai', 'Koyambedu bus stand', '2026-12-18 04:00 PM'),
          stage(3, 1, 'Hyderabad', 'MGBS bus stand', '2026-12-18 08:00 PM'), stage(4, 3, 'Bangalore', 'Majestic bus stand', '2026-12-18 10:00 PM')])
          if (city == null || p['city_id'] == city) p,
        {'id': 5, 'stage_name': 'meeting', 'destination': 'Gokarna', 'is_boarding_point': false, 'date_time': '2026-12-19 08:00 AM', 'batch_id': 7},
        {'id': 6, 'stage_name': 'meeting', 'destination': 'Dandeli', 'is_boarding_point': false, 'date_time': '2026-12-20 09:00 AM', 'batch_id': 7},
        for (final r in [stage(7, 3, 'Bangalore', 'Bangalore', '2026-12-21 04:00 AM', pickup: false, means: null), stage(8, 1, 'Hyderabad', 'Hyderabad', '2026-12-21 07:00 AM', pickup: false, means: null),
          stage(9, 4, 'Chennai', 'Chennai', '2026-12-21 11:00 AM', pickup: false, means: null), stage(10, 2, 'Vijayawada', 'Vijayawada', '2026-12-21 01:00 PM', pickup: false, means: null)])
          if (city == null || r['city_id'] == city) r,
      ],
    };
TrekDetailData trip(int? city) => TrekDetailData.fromJson(tripJson(city));

/// The server: a trip for the asked city, or an error. Every address asked for is kept.
final asked = <String>[];
void server({bool fails = false}) {
  asked.clear();
  Repository().dio.interceptors.insert(0, dio.InterceptorsWrapper(onRequest: (o, h) {
    if (!o.path.contains('city_id=')) return h.next(o);
    asked.add(o.path);
    final id = int.parse(RegExp(r'city_id=(\d+)').firstMatch(o.path)!.group(1)!);
    h.resolve(dio.Response(requestOptions: o, statusCode: 200, data: fails ? {'success': false, 'message': 'Try again'} : {'success': true, 'data': tripJson(id)}));
  }));
}

Future<void> fonts() async {
  final root = Directory('assets');
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(File(f).readAsBytes().then((b) => ByteData.view(b.buffer)));
    }
    await l.load();
  }

  final pop = root.listSync(recursive: true).whereType<File>().map((f) => f.path).where((p) => p.contains('Poppins') && p.endsWith('.ttf')).toList();
  await load('Poppins', pop);
  for (final w in ['regular', '500', '600', '700', '800']) {
    await load('Poppins_$w', pop.where((p) => p.contains(w == 'regular' ? 'Regular' : w == '500' ? 'Medium' : w == '600' ? 'SemiBold' : 'Bold')).toList());
  }
  final flutter = Platform.environment['FLUTTER_ROOT'] ?? '';
  final icons = File('$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) await load('MaterialIcons', [icons.path]);
  final roboto = File('$flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf');
  if (roboto.existsSync()) {
    await load('Roboto', [roboto.path, roboto.path.replaceAll('Regular', 'Bold'), roboto.path.replaceAll('Regular', 'Medium')]);
  }
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 150));
  }
}

Future<void> shot(WidgetTester t, String name) async {
  if (out.isEmpty) return; // pictures only when asked for
  await t.runAsync(() async {
    final image = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$out$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> show(WidgetTester t, Widget home, {Size size = const Size(1080, 2340)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 2.75;
  addTearDown(t.view.reset);
  await t.pumpWidget(RepaintBoundary(
    key: key,
    child: Sizer(builder: (_, __, ___) => GetMaterialApp(debugShowCheckedModeBanner: false, home: home)),
  ));
  await settle(t);
}

Future<void> close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 3));
  AnalyticsService.instance.resetForTest();
}

class _OneBooking extends DashboardController {
  _OneBooking(this.booking);
  final bh.BookingHistoryData booking;
  @override
  // ignore: must_call_super
  void onInit() {}
  @override
  Future<void> getBookingDetail({required dynamic bookingId}) async =>
      bookingDetailsObserver.value = ApiResult.success(bh.BookingDetailsResponseModel(success: true, data: booking));
  @override
  Future<void> getBookingHistory({required bool refresh}) async {}
  @override
  Future<void> fetchDetailScreenAds(String screen) async {}
}

void main() {
  setUpAll(fonts);
  setUp(() async {
    await installScreenTestEnv();
    cityListOpen.value = false;
    Get.testMode = true;
  });
  tearDown(() {
    teardownScreenTestEnv();
  });

  Widget card(String from, int price, String time) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Search from $from', style: const TextStyle(fontFamily: 'Poppins', fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TrekCardUI(
            title: 'Gokarna and Dandeli weekend', destinationName: 'Gokarna', vendorName: 'Sample Organiser', isFlexible: false,
            badgeText: '', durationText: '3D | 2N', departure: '2026-12-18', departureTime: time, availableSlots: 15, totalCapacity: 20, price: '₹$price',
          ),
        ]),
      );

  testWidgets('1 search', (t) async {
    await show(t, Scaffold(body: SafeArea(child: ListView(children: [card('Hyderabad', 7199, '08:00 PM'), card('Chennai', 8199, '04:00 PM')]))));
    expect(find.text('₹7,199'), findsOneWidget);
    expect(find.text('₹8,199'), findsOneWidget);
    expect(find.textContaining('18 Dec 2026'), findsNWidgets(2));
    await shot(t, '1-search');
    await close(t);
  });

  const cities = {2: 'Vijayawada', 4: 'Chennai', 1: 'Hyderabad', 3: 'Bangalore'};
  for (final pick in <int?>[null, 2, 4, 1, 3]) {
    testWidgets('trip ${pick == null ? 'no city' : cities[pick]}', (t) async {
      final c = Get.find<TrekController>();
      c.trekDetailData.value = trip(pick);
      c.selectedBoardingCityId.value = pick;
      final overflow = <String>[];
      final old = FlutterError.onError;
      FlutterError.onError = (d) => d.exceptionAsString().contains('overflowed') ? overflow.add(d.exceptionAsString()) : old?.call(d);
      await show(t, TrekDetailsScreen(trek: null));
      await t.drag(find.byType(CustomScrollView).first, const Offset(0, -420));
      await settle(t);
      if (pick != null) {
        expect(find.text('View all trek route'), findsNothing);
        for (final o in cities.entries) {
          expect(find.text(o.value), o.key == pick ? findsNWidgets(2) : findsNothing, reason: '${o.value} while ${cities[pick]} is chosen');
        }
        expect(find.text('Gokarna'), findsWidgets);
        expect(find.text('Dandeli'), findsOneWidget);
      }
      await shot(t, pick == null ? 'trip-no-city' : 'trip-${cities[pick]!.toLowerCase()}');
      FlutterError.onError = old;
      expect(overflow, isEmpty);
      await close(t);
    });
  }

  Future<TrekController> openTrip(WidgetTester t, int? city) async {
    final c = Get.find<TrekController>();
    c.trekDetailId.value = 1;
    c.trekDetailData.value = trip(city);
    c.selectedBoardingCityId.value = city;
    await show(t, TrekDetailsScreen(trek: null));
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -420));
    await settle(t);
    return c;
  }

  testWidgets('another city: asked from the server; its price, route and time replace the old ones', (t) async {
    server();
    final c = await openTrip(t, 4);
    expect(find.text('Hyderabad'), findsNothing);
    expect(find.text('₹8,199'), findsOneWidget);
    await t.tap(find.text('Other pickup cities'));
    await settle(t);
    for (final x in ['Hyderabad', 'Bangalore', 'Vijayawada']) {
      expect(find.text(x), findsOneWidget, reason: x);
    }
    await shot(t, 'trip-chennai-open');
    await t.runAsync(() async {
      await t.tap(find.text('Hyderabad'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(t);
    expect(asked.single, contains('city_id=1'));
    expect(c.selectedBoardingCityId.value, 1);
    expect(c.trekDetailData.value.basePrice, '7199.00');
    expect(find.text('₹7,199'), findsOneWidget);
    expect(find.text('Chennai'), findsNothing);
    expect(find.text('Hyderabad'), findsNWidgets(2));
    await close(t);
  });

  testWidgets('the server fails: the old city, price and route stay', (t) async {
    server(fails: true);
    final c = await openTrip(t, 4);
    await t.tap(find.text('Other pickup cities'));
    await settle(t);
    final old = FlutterError.onError;
    FlutterError.onError = (_) {};
    await t.runAsync(() async {
      await t.tap(find.text('Hyderabad'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(t);
    FlutterError.onError = old;
    t.takeException();
    expect([c.selectedBoardingCityId.value, c.trekDetailData.value.basePrice], [4, '8199.00']);
    expect(find.text('₹8,199'), findsOneWidget);
    await close(t);
  });

  testWidgets('no city: "From" the lowest, no route; the button opens the list and never goes on', (t) async {
    final c = await openTrip(t, null);
    expect(find.text('From ₹7,199'), findsOneWidget);
    expect(find.text('Dandeli'), findsNothing);
    expect(find.text('Continue'), findsNothing);
    await t.tap(find.text('Choose city'));
    await settle(t);
    expect(cityListOpen.value, isTrue);
    expect(c.trekBatchId.value, 0); // booking not started
    await close(t);
  });

  test('prices: after the organiser discount, lowest for "From"; bad or missing data is one price', () {
    final t = TrekDetailData.fromJson({...tripJson(4), 'has_discount': true, 'discount_type': 'percentage', 'discount_value': '10'});
    expect([cityPriceFor(t, 4), cityPriceFor(t, 1), cityPriceFor(t, 99), cityPriceFor(t, null), lowestCityPrice(t)], [7379.1, 6479.1, null, null, 6479.1]);
    for (final bad in [null, 'x', 5, {'1': 7199}, [], ['x'], [{'city_id': 1, 'price': 0}], [{'city_id': 1, 'price': 'abc'}], [{'price': 100}]]) {
      final one = TrekDetailData.fromJson({...tripJson(4), 'city_prices': bad});
      expect([cityPricesOf(one), lowestCityPrice(one)], [isEmpty, null], reason: '$bad');
    }
  });

  testWidgets('a one-price trip: no city card, no price bar, Continue as before', (t) async {
    final c = Get.find<TrekController>();
    c.trekDetailData.value = TrekDetailData.fromJson({...tripJson(4)}..remove('city_prices'));
    c.selectedBoardingCityId.value = 4;
    await show(t, TrekDetailsScreen(trek: null));
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Other pickup cities'), findsNothing);
    expect(find.text('per person'), findsNothing);
    await close(t);
  });

  testWidgets('4 checkout from Chennai', (t) async {
    final c = Get.find<TrekController>();
    c.trekDetailData.value = trip(4);
    c.selectedBoardingCityId.value = 4;
    c.travellerDetailList.value = [];
    Get.find<UserController>().userProfileData.value = UserProfileData(
      customer: Customer(id: 1, name: 'Sample', travelers: [Traveler(id: 1, name: 'Asha', age: 25, gender: 'Female'), Traveler(id: 2, name: 'Bala', age: 27, gender: 'Male')]),
    );
    c.calculateFareResponseModel.value = ApiResult.success(CalculateFareResponseModel(
      breakdown: BreakDownDataModel(baseTotal: 8199, gst: 0, platformFee: 10, finalAmount: 8209, cancellationPolicyType: 'standard', amountToPayNow: 8209),
    ));
    final old = FlutterError.onError;
    FlutterError.onError = (d) => d.exceptionAsString().contains('overflowed') ? debugPrint('OVERFLOW ${d.exceptionAsString()}') : old?.call(d);
    await show(t, TravellerInformationScreen());
    c.calculateFareResponseModel.value = ApiResult.success(CalculateFareResponseModel(
      breakdown: BreakDownDataModel(baseTotal: 8199, gst: 0, platformFee: 10, finalAmount: 8209, cancellationPolicyType: 'standard', amountToPayNow: 8209),
    ));
    await settle(t);
    await shot(t, '4-checkout-chennai');
    FlutterError.onError = old;
    await close(t);
  });

  testWidgets('5 booking page from Chennai', (t) async {
    teardownScreenTestEnv();
    Get.testMode = true;
    Get.put<DashboardController>(
      _OneBooking(bh.BookingHistoryData.fromJson({
        'id': 77, 'booking_number': 'SAMPLE', 'status': 'confirmed', 'can_cancel': true, 'source_city_name': 'Chennai', 'total_travelers': 2,
        'total_basic_cost': '16398.00', 'platform_fees': '10.00', 'final_amount': '16408.00', 'gst_amount': '0.00', 'remaining_amount': '0.00',
        'batch': {'id': 9, 'start_date': '2026-12-18', 'end_date': '2026-12-21'},
        'trek': {'id': 7, 'title': 'Gokarna and Dandeli weekend', 'destination_name': 'Gokarna', 'boarding_point': 'Koyambedu bus stand', 'boarding_time': '2026-12-18 04:00 PM'},
      })),
      permanent: true,
    );
    await installScreenTestEnv();
    final old = FlutterError.onError;
    FlutterError.onError = (d) => d.exceptionAsString().contains('overflowed') ? debugPrint('OVERFLOW ${d.exceptionAsString()}') : old?.call(d);
    await show(t, const BookingsUpcomingScreen(bookingId: 77), size: const Size(1080, 4200));
    await shot(t, '5-booking-chennai');
    FlutterError.onError = old;
    debugPrint('CHENNAI ${find.textContaining('Chennai').evaluate().length} TOTAL ${find.textContaining('16,408').evaluate().length}');
    await close(t);
  });
}
