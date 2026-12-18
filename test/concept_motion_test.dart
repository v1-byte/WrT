import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/radar_scan.dart';
import 'package:wrt_flutter/widgets/scramble_text.dart';
import 'package:wrt_flutter/widgets/shield_badge.dart';

Widget _wrap(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  group('RadarScan', () {
    test('RadarBlip.seeded deterministik dan di dalam jangkauan', () {
      final a = RadarBlip.seeded('IP', Colors.red);
      final b = RadarBlip.seeded('IP', Colors.red);
      expect(a.angle, b.angle);
      expect(a.radius, b.radius);
      expect(a.radius, inInclusiveRange(0.28, 0.9));
    });

    testWidgets('berputar dan menggambar titik tanpa error', (t) async {
      await t.pumpWidget(_wrap(RadarScan(
        blips: [RadarBlip.seeded('a', Colors.green), RadarBlip.seeded('b', Colors.red, pulse: true)],
      )));
      await t.pump(const Duration(milliseconds: 700));
      await t.pump(const Duration(milliseconds: 700));
      expect(t.takeException(), isNull);
    });

    testWidgets('animasi dimatikan = diam dan bisa settle', (t) async {
      await t.pumpWidget(_wrap(const RadarScan(), reduce: true));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });

  group('ShieldBadge', () {
    testWidgets('pindah off -> active -> leak tanpa error, label tepat', (t) async {
      Future<void> show(ShieldState s) async {
        await t.pumpWidget(_wrap(ShieldBadge(state: s)));
        await t.pump(const Duration(milliseconds: 300));
        await t.pump(const Duration(milliseconds: 900));
      }

      await show(ShieldState.off);
      expect(find.bySemanticsLabel('Perlindungan mati'), findsOneWidget);
      await show(ShieldState.active);
      expect(find.bySemanticsLabel('Perlindungan aktif'), findsOneWidget);
      await show(ShieldState.leak);
      expect(find.bySemanticsLabel('Ada kebocoran'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('animasi dimatikan = bisa settle', (t) async {
      await t.pumpWidget(_wrap(const ShieldBadge(state: ShieldState.active), reduce: true));
      await t.pumpAndSettle();
    });
  });

  group('ScrambleText', () {
    String shown(WidgetTester t) => t.widget<Text>(find.byType(Text)).data!;

    testWidgets('awal tampil apa adanya, tanpa animasi', (t) async {
      await t.pumpWidget(_wrap(const ScrambleText('192.168.1.1')));
      expect(shown(t), '192.168.1.1');
    });

    testWidgets('saat berubah: acak dulu (bentuk sama), lalu menyatu', (t) async {
      await t.pumpWidget(_wrap(const ScrambleText('192.168.1.1')));
      await t.pumpWidget(_wrap(const ScrambleText('10.20.30.40')));
      await t.pump(const Duration(milliseconds: 80));
      final mid = shown(t);
      expect(mid, isNot('10.20.30.40'));
      expect(mid.length, 11);
      for (final i in [2, 5, 8]) {
        expect(mid[i], '.');
      }
      await t.pumpAndSettle();
      expect(shown(t), '10.20.30.40');
    });

    testWidgets('animasi dimatikan: nilai baru langsung tampil', (t) async {
      await t.pumpWidget(_wrap(const ScrambleText('a1'), reduce: true));
      await t.pumpWidget(_wrap(const ScrambleText('b2'), reduce: true));
      expect(shown(t), 'b2');
    });

    testWidgets('animateOnFirstBuild mengacak lalu menyatu', (t) async {
      await t.pumpWidget(_wrap(const ScrambleText('Hello 123', animateOnFirstBuild: true)));
      await t.pump(const Duration(milliseconds: 60));
      expect(shown(t), isNot('Hello 123'));
      await t.pumpAndSettle();
      expect(shown(t), 'Hello 123');
    });
  });
}
