import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/location_service.dart';

void main() {
  group('inIndonesiaBox', () {
    test('titik di dalam kepulauan Indonesia', () {
      expect(LocationService.inIndonesiaBox(-6.2088, 106.8456), isTrue); // Jakarta
      expect(LocationService.inIndonesiaBox(5.8944, 95.3190), isTrue); // Sabang
      expect(LocationService.inIndonesiaBox(-2.5337, 140.7181), isTrue); // Jayapura
      expect(LocationService.inIndonesiaBox(-10.9, 123.1), isTrue); // Rote
    });

    test('titik di luar', () {
      expect(LocationService.inIndonesiaBox(51.5, -0.12), isFalse); // London
      expect(LocationService.inIndonesiaBox(-33.87, 151.2), isFalse); // Sydney
    });
  });

  group('placeFromAddress', () {
    test('ringkas alamat Indonesia', () {
      final p = LocationService.placeFromAddress({
        'display_name': 'Jalan Medan Merdeka, Gambir, Jakarta Pusat, DKI Jakarta, Indonesia',
        'address': {
          'road': 'Jalan Medan Merdeka',
          'suburb': 'Gambir',
          'city': 'Jakarta Pusat',
          'state': 'DKI Jakarta',
          'country': 'Indonesia',
          'country_code': 'id',
        },
      });
      expect(p.shortName, 'Jalan Medan Merdeka, Gambir');
      expect(p.region, 'DKI Jakarta, Indonesia');
      expect(p.isIndonesia, isTrue);
    });

    test('tanpa address memakai display_name', () {
      final p = LocationService.placeFromAddress({
        'display_name': 'Monas, Gambir, Jakarta',
      });
      expect(p.shortName, 'Monas, Gambir');
      expect(p.isIndonesia, isFalse);
    });

    test('negara lain bukan Indonesia', () {
      final p = LocationService.placeFromAddress({
        'display_name': 'Kuala Lumpur, Malaysia',
        'address': {'city': 'Kuala Lumpur', 'country': 'Malaysia', 'country_code': 'my'},
      });
      expect(p.isIndonesia, isFalse);
      expect(p.region, 'Malaysia');
    });
  });

  group('parseCoordinates', () {
    test('format dasar & tautan Maps', () {
      expect(LocationService.parseCoordinates('-6.2088, 106.8456'), (-6.2088, 106.8456));
      expect(
        LocationService.parseCoordinates('https://www.google.com/maps/@-7.2575,112.7521,15z'),
        (-7.2575, 112.7521),
      );
      expect(LocationService.parseCoordinates('geo:-8.6705,115.2126'), (-8.6705, 115.2126));
    });

    test('tolak di luar rentang', () {
      expect(LocationService.parseCoordinates('200, 300'), isNull);
      expect(LocationService.parseCoordinates('bukan koordinat'), isNull);
    });
  });
}
