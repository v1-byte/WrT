import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/logo_flight.dart';

Widget _wrap(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: child),
      ),
    );

void main() {
  tearDown(() => LogoFlight.progress.value = null);

  group('opasitas', () {
    test('ikon tujuan: normal tanpa penerbangan, tersembunyi lalu muncul', () {
      expect(flightTargetOpacity(null), 1);
      expect(flightTargetOpacity(0), 0);
      expect(flightTargetOpacity(0.7), 0);
      expect(flightTargetOpacity(0.85), closeTo(0.5, 1e-9));
      expect(flightTargetOpacity(1), 1);
    });

    test('logo terbang: penuh lalu memudar saat mendarat', () {
      expect(flightLogoOpacity(0), 1);
      expect(flightLogoOpacity(0.75), 1);
      expect(flightLogoOpacity(0.875), closeTo(0.5, 1e-9));
      expect(flightLogoOpacity(1), 0);
    });
  });

  group('LogoFlightTarget', () {
    testWidgets('mendaftar sebagai tujuan dan punya kotak di layar', (t) async {
      await t.pumpWidget(_wrap(const Center(
        child: LogoFlightTarget(child: SizedBox(width: 44, height: 44)),
      )));
      await t.pump();
      final r = LogoFlight.targetRect();
      expect(r, isNotNull);
      expect(r!.size, const Size(44, 44));
    });

    testWidgets('tersembunyi selama penerbangan', (t) async {
      await t.pumpWidget(_wrap(const Center(
        child: LogoFlightTarget(child: SizedBox(width: 44, height: 44)),
      )));
      LogoFlight.progress.value = 0.2;
      await t.pump();
      final o = t.widget<Opacity>(find.descendant(
          of: find.byType(LogoFlightTarget), matching: find.byType(Opacity)));
      expect(o.opacity, 0);
    });
  });

  group('LogoFlightOverlay', () {
    testWidgets('terbang ke tujuan lalu memanggil onDone', (t) async {
      var done = false;
      await t.pumpWidget(_wrap(Stack(
        children: [
          const Center(
            child: LogoFlightTarget(child: SizedBox(width: 44, height: 44)),
          ),
          Positioned.fill(
            child: LogoFlightOverlay(
              from: const Rect.fromLTWH(20, 20, 168, 168),
              onDone: () => done = true,
            ),
          ),
        ],
      )));
      await t.pump(const Duration(milliseconds: 400));
      expect(LogoFlight.progress.value, isNotNull);
      await t.pump(const Duration(milliseconds: 600));
      await t.pump();
      expect(done, isTrue);
      expect(t.takeException(), isNull);
    });

    testWidgets('animasi dimatikan: langsung selesai tanpa terbang', (t) async {
      var done = false;
      await t.pumpWidget(_wrap(
        LogoFlightOverlay(
          from: const Rect.fromLTWH(0, 0, 100, 100),
          onDone: () => done = true,
        ),
        reduce: true,
      ));
      await t.pump();
      await t.pump();
      expect(done, isTrue);
    });
  });
}
