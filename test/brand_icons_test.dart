import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/brand_icons.dart';

void main() {
  testWidgets('ikon bumi terpilih berputar, yang tidak terpilih tidak', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: Row(children: [
        GlobeNavIcon(selected: false),
        GlobeNavIcon(selected: true),
      ])),
    ));
    final globes = find.byType(GlobeNavIcon);
    expect(find.descendant(of: globes.first, matching: find.byType(RotationTransition)), findsNothing);
    expect(find.descendant(of: globes.last, matching: find.byType(RotationTransition)), findsOneWidget);
    expect(find.byIcon(Icons.public), findsOneWidget);
    expect(find.byIcon(Icons.public_outlined), findsOneWidget);
  });

  testWidgets('gear WRT Droid terpilih ada dan tidak meluap dengan teks besar', (t) async {
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: const Scaffold(body: Center(child: AndroidGearNavIcon(selected: true))),
      ),
    ));
    expect(find.byIcon(Icons.android), findsOneWidget);
    expect(find.byIcon(Icons.settings), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('satelit profil punya label aksesibilitas', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: Center(child: FloatingSatelliteIcon())),
    ));
    expect(find.bySemanticsLabel('Profil perangkat sudah lengkap'), findsOneWidget);
    handle.dispose();
  });
}
