import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/flow_steps.dart';
import 'package:wrt_flutter/widgets/fx.dart';

Widget _app(Widget child, {bool reduced = false}) => MaterialApp(
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(disableAnimations: reduced),
        child: w!,
      ),
      home: Scaffold(body: child),
    );

void main() {
  testWidgets('AuroraBackdrop menggambar dan tidak menerima sentuhan', (t) async {
    await t.pumpWidget(_app(const Stack(children: [
      Positioned.fill(
        child: AuroraBackdrop(colors: [Colors.blue, Colors.purple]),
      ),
      Text('di atas'),
    ])));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(AuroraBackdrop), findsOneWidget);
    expect(find.text('di atas'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('AuroraBackdrop diam saat animasi dimatikan', (t) async {
    await t.pumpWidget(_app(
      const AuroraBackdrop(colors: [Colors.blue]),
      reduced: true,
    ));
    // Tanpa controller berjalan, pumpAndSettle langsung selesai.
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('ShineSweep menampilkan child dan berjalan setelah jeda', (t) async {
    await t.pumpWidget(_app(const ShineSweep(
      delay: Duration(milliseconds: 100),
      child: Text('logo'),
    )));
    await t.pump(const Duration(milliseconds: 150));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('logo'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('ShineSweep tidak membungkus child saat animasi dimatikan',
      (t) async {
    await t.pumpWidget(_app(const ShineSweep(child: Text('logo')), reduced: true));
    await t.pumpAndSettle();
    expect(find.byType(ShaderMask), findsNothing);
    expect(find.text('logo'), findsOneWidget);
  });

  testWidgets('Breathing menampilkan child', (t) async {
    await t.pumpWidget(_app(const Breathing(child: Icon(Icons.shield))));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byIcon(Icons.shield), findsOneWidget);
  });

  testWidgets('FlowSteps: langkah selesai menampilkan centang', (t) async {
    await t.pumpWidget(_app(const FlowSteps(current: 2), reduced: true));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsNWidgets(2));
    expect(find.text('Siap'), findsOneWidget);
  });
}
