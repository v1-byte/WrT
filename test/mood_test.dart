import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/ip_guard.dart' show GuardLevel;
import 'package:wrt_flutter/widgets/gear_boot.dart';
import 'package:wrt_flutter/widgets/mood.dart';
import 'package:wrt_flutter/widgets/particle_network.dart';

Widget _wrap(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: child),
      ),
    );

GearBootBanner _gear(Mood mood, {String? err}) => GearBootBanner(
      title: 'WRT Droid',
      body: 'tes',
      background: Colors.black12,
      accent: Colors.blue,
      accent2: Colors.teal,
      foreground: Colors.black,
      mood: mood,
      errorLine: err,
    );

void main() {
  group('Mood', () {
    test('warna: hijau aman, oranye peringatan, merah galat', () {
      expect(Mood.ok.tint(Colors.blue), kMoodOk);
      expect(Mood.warn.tint(Colors.blue), kMoodWarn);
      expect(Mood.error.tint(Colors.blue), kMoodError);
      expect(Mood.idle.tint(Colors.blue), Colors.blue);
      expect(Mood.active.tint(Colors.blue), Colors.blue);
    });

    test('aktif lebih cepat dari siaga', () {
      expect(Mood.active.speed, greaterThan(Mood.idle.speed));
    });

    test('moodFromGuard memetakan semua tingkat', () {
      expect(moodFromGuard(null), Mood.idle);
      expect(moodFromGuard(GuardLevel.ok), Mood.ok);
      expect(moodFromGuard(GuardLevel.warn), Mood.warn);
      expect(moodFromGuard(GuardLevel.block), Mood.error);
    });

    test('moodForDroid: galat menang atas aktif', () {
      expect(moodForDroid(hasError: true, nativeActive: true), Mood.error);
      expect(moodForDroid(hasError: false, nativeActive: true), Mood.active);
      expect(moodForDroid(hasError: false, nativeActive: false), Mood.idle);
    });

    test('gearStutter: berputar sebentar lalu macet, berulang', () {
      expect(gearStutter(0.05), 1.0);
      expect(gearStutter(0.6), lessThan(0.1));
      expect(gearStutter(1.2 + 0.05), 1.0);
    });
  });

  group('GearBootBanner', () {
    testWidgets('siaga dan aktif tampil tanpa error', (t) async {
      await t.pumpWidget(_wrap(_gear(Mood.idle)));
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpWidget(_wrap(_gear(Mood.active)));
      await t.pump(const Duration(milliseconds: 600));
      expect(t.takeException(), isNull);
    });

    testWidgets('galat menampilkan baris merah menggantikan log boot',
        (t) async {
      await t.pumpWidget(_wrap(_gear(Mood.error, err: 'Gagal memuat data')));
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('✗ Gagal memuat data'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('animasi dimatikan = diam dan bisa settle', (t) async {
      await t.pumpWidget(_wrap(_gear(Mood.active), reduce: true));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });

  group('ParticleBanner', () {
    Widget banner(Mood m) => SizedBox(
          height: 120,
          child: ParticleBanner(
            icon: Icons.language,
            title: 'WRT Web',
            body: 'tes',
            background: Colors.black12,
            accent: Colors.blue,
            accent2: Colors.teal,
            foreground: Colors.black,
            mood: m,
          ),
        );

    testWidgets('semua suasana tergambar, termasuk paket data saat ok',
        (t) async {
      for (final m in Mood.values) {
        await t.pumpWidget(_wrap(banner(m)));
        await t.pump(const Duration(milliseconds: 300));
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull, reason: '$m');
      }
    });
  });
}
