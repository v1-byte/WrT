import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/motion.dart';

Widget _wrap(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: child),
      ),
    );

double _opacity(WidgetTester t) =>
    t.widget<Opacity>(find.descendant(of: find.byType(Reveal), matching: find.byType(Opacity))).opacity;

void main() {
  testWidgets('Reveal: mulai transparan lalu penuh setelah animasi', (t) async {
    await t.pumpWidget(_wrap(const Reveal(index: 3, child: Text('halo'))));
    expect(_opacity(t), lessThan(1));
    await t.pumpAndSettle();
    expect(_opacity(t), 1);
    expect(find.text('halo'), findsOneWidget);
  });

  testWidgets('Reveal: langsung tampil bila animasi dimatikan', (t) async {
    await t.pumpWidget(_wrap(const Reveal(child: Text('halo')), reduce: true));
    expect(_opacity(t), 1);
  });

  testWidgets('PulseDot: tidak aktif = tidak ada animasi berjalan', (t) async {
    await t.pumpWidget(_wrap(const PulseDot(active: false)));
    await t.pumpAndSettle(); // akan menggantung bila ada animasi berulang
  });

  testWidgets('PulseDot: aktif lalu dimatikan berhenti', (t) async {
    await t.pumpWidget(_wrap(const PulseDot(active: true)));
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpWidget(_wrap(const PulseDot(active: false)));
    await t.pumpAndSettle();
  });

  testWidgets('Pressable tidak mencuri ketukan tombol di dalamnya', (t) async {
    var taps = 0;
    await t.pumpWidget(_wrap(Pressable(
      child: FilledButton(onPressed: () => taps++, child: const Text('ok')),
    )));
    await t.tap(find.text('ok'));
    await t.pumpAndSettle();
    expect(taps, 1);
  });
}
