import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/data_tunnel.dart';
import 'package:wrt_flutter/widgets/hold_to_activate.dart';
import 'package:wrt_flutter/widgets/location_globe.dart';

Widget _wrap(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  group('DataTunnel', () {
    testWidgets('lewat proxy dan tanpa proxy tampil tanpa error', (t) async {
      await t.pumpWidget(_wrap(const SizedBox(width: 320, child: DataTunnel(viaProxy: true))));
      await t.pump(const Duration(milliseconds: 700));
      await t.pump(const Duration(milliseconds: 700));
      expect(find.bySemanticsLabel('Data dari HP keluar lewat proxy'), findsOneWidget);
      await t.pumpWidget(_wrap(const SizedBox(width: 320, child: DataTunnel(viaProxy: false))));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.bySemanticsLabel('Data dari HP keluar langsung tanpa proxy'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('animasi dimatikan = bisa settle', (t) async {
      await t.pumpWidget(_wrap(const SizedBox(width: 320, child: DataTunnel(viaProxy: true)), reduce: true));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });

  group('LocationGlobe', () {
    testWidgets('berputar ke titik baru dan menjatuhkan pin tanpa error', (t) async {
      Widget g(double lat, double lng, int token) => _wrap(SizedBox(
            width: 320,
            child: LocationGlobe(
              lat: lat,
              lng: lng,
              fromLat: 35.68,
              fromLng: 139.69,
              applied: token > 0,
              dropToken: token,
            ),
          ));
      await t.pumpWidget(g(-6.2, 106.8, 0));
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpWidget(g(51.5, -0.12, 0));
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 600));
      await t.pumpWidget(g(51.5, -0.12, 1));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 250));
      }
      expect(t.takeException(), isNull);
    });

    testWidgets('animasi dimatikan = bisa settle', (t) async {
      await t.pumpWidget(_wrap(const SizedBox(width: 320, child: LocationGlobe(lat: 0, lng: 0)), reduce: true));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });

  group('HoldToActivateButton', () {
    testWidgets('ditahan penuh -> aktif; dilepas lebih awal -> tidak', (t) async {
      var fired = 0;
      await t.pumpWidget(_wrap(SizedBox(
        width: 300,
        child: HoldToActivateButton(label: 'Tahan', onActivated: () => fired++),
      )));

      var g = await t.startGesture(t.getCenter(find.byType(HoldToActivateButton)));
      await t.pump(const Duration(milliseconds: 150));
      await t.pump(const Duration(milliseconds: 400));
      await g.up();
      await t.pump(const Duration(milliseconds: 400));
      expect(fired, 0);

      g = await t.startGesture(t.getCenter(find.byType(HoldToActivateButton)));
      await t.pump(const Duration(milliseconds: 150));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(fired, 1);
      await g.up();
      await t.pump(const Duration(milliseconds: 1200));
      expect(t.takeException(), isNull);
    });

    testWidgets('pembaca layar mengaktifkan lewat ketukan tanpa menahan', (t) async {
      final h = t.ensureSemantics();
      var fired = 0;
      await t.pumpWidget(_wrap(HoldToActivateButton(label: 'Tahan', onActivated: () => fired++)));
      final node = t.getSemantics(find.bySemanticsLabel('Tahan'));
      t.binding.pipelineOwner.semanticsOwner!.performAction(node.id, SemanticsAction.tap);
      await t.pump(const Duration(milliseconds: 500));
      expect(fired, 1);
      h.dispose();
    });

    testWidgets('onActivated null = tidak aktif', (t) async {
      await t.pumpWidget(_wrap(const SizedBox(width: 300, child: HoldToActivateButton(label: 'Tahan', onActivated: null))));
      final g = await t.startGesture(t.getCenter(find.byType(HoldToActivateButton)));
      await t.pump(const Duration(milliseconds: 1200));
      await g.up();
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
    });
  });
}
