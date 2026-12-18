import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/particle_network.dart';

Widget _wrap(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: Center(child: SizedBox(width: 320, height: 120, child: child))),
      ),
    );

void main() {
  testWidgets('ParticleNetwork berjalan, merespons sentuhan, tanpa error', (t) async {
    await t.pumpWidget(_wrap(const ParticleNetwork(color: Colors.teal, color2: Colors.indigo)));
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 100));
    final g = await t.startGesture(const Offset(160, 300));
    await g.moveBy(const Offset(30, 10));
    await t.pump(const Duration(milliseconds: 100));
    await g.up();
    await t.pump(const Duration(milliseconds: 100));
    expect(t.takeException(), isNull);
  });

  testWidgets('ParticleNetwork: animasi dimatikan = bingkai diam, bisa settle', (t) async {
    await t.pumpWidget(_wrap(const ParticleNetwork(color: Colors.teal), reduce: true));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('ParticleBanner menampilkan judul dan isi', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ParticleBanner(
          icon: Icons.language,
          title: 'WRT Web',
          body: 'isi',
          background: Colors.teal.shade100,
          accent: Colors.teal,
          accent2: Colors.indigo,
          foreground: Colors.black,
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('WRT Web'), findsOneWidget);
    expect(find.text('isi'), findsOneWidget);
  });
}
