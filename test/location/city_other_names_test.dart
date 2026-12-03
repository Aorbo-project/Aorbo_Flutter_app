// 3 Dec 2026, seen on the phone: typing "New Delhi" (and "Vizag", "Mysuru"...) found nothing.
import 'dart:io';

import 'package:arobo_app/models/dashboard/cities_model.dart';
import 'package:arobo_app/utils/location_search.dart';
import 'package:flutter_test/flutter_test.dart';

LocationEntry city(int id, String name, [String? aliases]) =>
    LocationEntry(id: id, name: name, normalized: normalizeLocationName(name), aliases: aliases);

void main() {
  final cities = [
    city(1, 'Delhi', 'New Delhi'),
    city(2, 'Visakhapatnam', 'Vizag,Vishakhapatnam'),
    city(3, 'Mysore', 'Mysuru'),
    city(4, 'Bangalore', 'Bengaluru'),
    city(5, 'Hyderabad'),
    city(6, 'Gurgaon', ' Gurugram , '),
  ];
  String first(String q) => filterLocations(cities, q).first.name;

  test('another name finds the city, also half typed, with capitals or a small mistake', () {
    expect(first('New Delhi'), 'Delhi');
    expect(first('new de'), 'Delhi');
    expect(first('VIZAG'), 'Visakhapatnam');
    expect(first('Mysuru'), 'Mysore');
    expect(first('Bengaluru'), 'Bangalore');
    expect(first('Bengalaru'), 'Bangalore');
    expect(first('Gurugram'), 'Gurgaon');
  });

  test('a city shows once, and a city without other names is as before', () {
    expect(filterLocations(cities, 'Delhi').where((e) => e.id == 1).length, 1);
    expect(filterLocations(cities, 'vis').where((e) => e.id == 2).length, 1);
    expect(city(5, 'Hyderabad').otherNames, isEmpty);
    expect(city(6, 'Gurgaon', ' Gurugram , ').otherNames, ['gurugram']);
  });

  test('"Did you mean" knows other names', () {
    expect(didYouMean(cities, 'Vizaag').map((e) => e.name), contains('Visakhapatnam'));
  });

  test('the saved list on the phone keeps them; an old server without them is fine', () {
    final d = Data.fromJson({'id': 1, 'cityName': 'Delhi', 'isPopular': true, 'aliases': 'New Delhi'});
    expect(Data.fromJson(d.toJson()).aliases, 'New Delhi');
    final old = Data.fromJson({'id': 5, 'cityName': 'Hyderabad', 'isPopular': true});
    expect(old.aliases, isNull);
    expect(old.toJson().containsKey('aliases'), isFalse);
  });

  test('the picker passes them on', () {
    final src = File('lib/screens/source_location_screen.dart').readAsStringSync();
    expect(src.contains('aliases: c.aliases'), isTrue);
    expect(src.contains('_cityByName.putIfAbsent(other'), isTrue);
  });
}
