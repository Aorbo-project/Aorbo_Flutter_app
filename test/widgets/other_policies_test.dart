// Owner, 4 Dec 2026: Other Policies in the page's look, each point on its own line, three shown,
// "View all" opens the rest and "Show less" closes them. Real text: live trek 478 (Manali Kasol Shimla).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:arobo_app/controller/trek_controller.dart';
import 'package:arobo_app/freezed_models/treks/trek_detail_model.dart';
import 'package:arobo_app/screens/trek_details_screen.dart';
import 'package:arobo_app/services/analytics_service.dart';
import 'package:arobo_app/utils/policy_points.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:sizer/sizer.dart';

import '../responsive/screen_responsive_harness.dart';

final real = jsonDecode(File('test/fixtures/policies_478.json').readAsStringSync()) as Map<String, dynamic>;
final shots = Platform.environment['POLICY_SHOTS'] ?? '';
final key = GlobalKey();

Future<void> fonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(File(f).readAsBytes().then((b) => ByteData.view(b.buffer)));
    }
    await l.load();
  }
  final pop = Directory('assets').listSync(recursive: true).whereType<File>().map((f) => f.path).where((p) => p.contains('Poppins') && p.endsWith('.ttf')).toList();
  await load('Poppins', pop);
  for (final w in ['regular', '500', '600', '700', '800']) {
    await load('Poppins_$w', pop.where((p) => p.contains(w == 'regular' ? 'Regular' : w == '500' ? 'Medium' : w == '600' ? 'SemiBold' : 'Bold')).toList());
  }
  final icons = File('${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) await load('MaterialIcons', [icons.path]);
}

void main() {
  setUpAll(fonts);
  group('the text as separate points', () {
    test('numbered lines (the real Manali rules): 9 or more points, numbers taken off', () {
      final p = policyPoints(real['trekking_rules'] as String);
      expect(p.length, greaterThanOrEqualTo(9));
      expect(p.first, startsWith('Eligibility'));
      expect(p.every((x) => !RegExp(r'^\d').hasMatch(x)), isTrue);
    });
    test('all on one line, bullets, a wrapped line, plain paragraphs, nothing', () {
      expect(policyPoints('1. Carry ID 2. No alcohol 3. Follow the captain'), ['Carry ID', 'No alcohol', 'Follow the captain']);
      expect(policyPoints('- Carry ID\n• No alcohol\n* Be on time'), ['Carry ID', 'No alcohol', 'Be on time']);
      expect(policyPoints('1. Carry a valid ID\n   at all times\n2. No alcohol'), ['Carry a valid ID at all times', 'No alcohol']);
      expect(policyPoints('Carry ID.\nNo alcohol.'), ['Carry ID.', 'No alcohol.']);
      expect(policyPoints('Just one sentence about the trip.'), ['Just one sentence about the trip.']);
      for (final empty in [null, '', '   ', '\n\n']) {
        expect(policyPoints(empty), isEmpty);
      }
    });
  });

  group('on the trip page', () {
    setUp(installScreenTestEnv);
    tearDown(teardownScreenTestEnv);

    Future<void> shot(WidgetTester t, String name) async {
      if (shots.isEmpty) return;
      await t.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$shots$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    testWidgets('three shown; View all opens every point; Show less closes', (t) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 2.75;
      addTearDown(t.view.reset);
      Get.find<TrekController>().trekDetailData.value = TrekDetailData.fromJson({
        'id': 478, 'title': 'Manali Kasol Shimla', 'batch_id': 1, ...real,
      });
      final overflow = <String>[];
      final old = FlutterError.onError;
      FlutterError.onError = (d) => d.exceptionAsString().contains('overflowed') ? overflow.add(d.exceptionAsString()) : old?.call(d);
      await t.pumpWidget(RepaintBoundary(key: key, child: Sizer(builder: (_, __, ___) => GetMaterialApp(debugShowCheckedModeBanner: false, home: TrekDetailsScreen(trek: null)))));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
      final rules = policyPoints(real['trekking_rules'] as String);
      await t.scrollUntilVisible(find.text('Trekking Rules'), 300, scrollable: find.byType(Scrollable).first);
      await t.drag(find.byType(Scrollable).first, const Offset(0, -250));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text(rules[2]), findsOneWidget);
      expect(find.text(rules[3]), findsNothing);
      expect(find.text('View all ${rules.length}'), findsOneWidget);
      await shot(t, 'policies-closed');

      await t.tap(find.text('View all ${rules.length}'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text(rules.last), findsOneWidget);
      expect(find.text('Show less'), findsOneWidget);
      await shot(t, 'policies-open');

      // into the middle of the screen, clear of the Continue bar at the bottom
      await t.ensureVisible(find.text('Show less'));
      await t.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('Show less'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text(rules[3]), findsNothing);
      expect(find.text('View all ${rules.length}'), findsOneWidget);
      FlutterError.onError = old;
      expect(overflow, isEmpty);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
      AnalyticsService.instance.resetForTest();
    });
  });
}
