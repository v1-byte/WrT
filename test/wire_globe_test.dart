import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/mood.dart';
import 'package:wrt_flutter/widgets/wire_globe.dart';

Widget _wrap(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  group('globeProject', () {
    test('titik di pusat pandang: di tengah dan menghadap kita', () {
      final p = globeProject(10, 20, centerLat: 10, centerLng: 20);
      expect(p.x, closeTo(0, 1e-9));
      expect(p.y, closeTo(0, 1e-9));
      expect(p.z, closeTo(1, 1e-9));
      expect(p.visible, isTrue);
    });

    test('sisi seberang bola tidak terlihat', () {
      final p = globeProject(0, 180, centerLat: 0, centerLng: 0);
      expect(p.visible, isFalse);
    });

    test('timur dari pusat ada di kanan, utara ada di atas', () {
      expect(globeProject(0, 30, centerLat: 0, centerLng: 0).x, greaterThan(0));
      expect(globeProject(30, 0, centerLat: 0, centerLng: 0).y, greaterThan(0));
    });

    test('r mengangkat titik dari permukaan', () {
      final a = globeProject(0, 0, centerLat: 0, centerLng: 0);
      final b = globeProject(0, 0, centerLat: 0, centerLng: 0, r: 1.2);
      expect(b.z, closeTo(a.z * 1.2, 1e-9));
    });
  });

  group('greatCircleAt', () {
    test('ujung busur sama dengan titik awal dan akhir', () {
      final s = greatCircleAt(-6.2, 106.8, 35.7, 139.7, 0);
      final e = greatCircleAt(-6.2, 106.8, 35.7, 139.7, 1);
      expect(s[0], closeTo(-6.2, 1e-6));
      expect(s[1], closeTo(106.8, 1e-6));
      expect(e[0], closeTo(35.7, 1e-6));
      expect(e[1], closeTo(139.7, 1e-6));
    });

    test('dua titik sama tidak menghasilkan NaN', () {
      final m = greatCircleAt(10, 20, 10, 20, 0.5);
      expect(m[0].isNaN, isFalse);
      expect(m[1].isNaN, isFalse);
    });

    test('titik tengah ada di antara kedua ujung', () {
      final m = greatCircleAt(0, 0, 0, 90, 0.5);
      expect(m[0], closeTo(0, 1e-6));
      expect(m[1], closeTo(45, 1e-6));
      expect(math.max(m[1], 0), greaterThan(0));
    });
  });

  group('WireGlobe', () {
    testWidgets('berputar tanpa target dan tanpa error', (t) async {
      await t.pumpWidget(_wrap(const SizedBox(
          width: 140,
          height: 132,
          child: WireGlobe(color: Colors.teal, color2: Colors.indigo))));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
    });

    testWidgets('menghadap target di semua suasana', (t) async {
      for (final m in Mood.values) {
        await t.pumpWidget(_wrap(SizedBox(
            width: 140,
            height: 132,
            child: WireGlobe(
                color: Colors.teal, mood: m, targetLat: -6.2, targetLng: 106.8))));
        await t.pump(const Duration(milliseconds: 300));
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull, reason: '$m');
      }
    });

    testWidgets('animasi dimatikan = diam dan bisa settle', (t) async {
      await t.pumpWidget(_wrap(
          const SizedBox(
              width: 140, height: 132, child: WireGlobe(color: Colors.teal)),
          reduce: true));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });

    testWidgets('GlobeBanner menampilkan judul dan isi', (t) async {
      await t.pumpWidget(_wrap(const SizedBox(
        width: 360,
        child: GlobeBanner(
          icon: Icons.language,
          title: 'WRT Web',
          body: 'Tempel alamat situs',
          background: Colors.black12,
          accent: Colors.blue,
          accent2: Colors.teal,
          foreground: Colors.black,
        ),
      )));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('WRT Web'), findsOneWidget);
      expect(find.text('Tempel alamat situs'), findsOneWidget);
    });
  });
}
