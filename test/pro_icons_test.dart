import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wrt_flutter/providers/app_state.dart';
import 'package:wrt_flutter/widgets/pro_icons.dart';

Widget _wrap(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  testWidgets('ProIconButton: 48 dp, memanggil onPressed, punya label', (t) async {
    final h = t.ensureSemantics();
    var taps = 0;
    await t.pumpWidget(_wrap(ProIconButton(
      icon: Icons.settings_outlined,
      tooltip: 'Pengaturan',
      onPressed: () => taps++,
    )));
    expect(t.getSize(find.byType(ProIconButton)).height, greaterThanOrEqualTo(48));
    expect(find.bySemanticsLabel('Pengaturan'), findsOneWidget);
    await t.tap(find.byType(ProIconButton));
    await t.pumpAndSettle();
    expect(taps, 1);
    h.dispose();
  });

  testWidgets('ProIconButton nonaktif tidak memanggil apa pun', (t) async {
    await t.pumpWidget(_wrap(const ProIconButton(
      icon: Icons.apps,
      tooltip: 'Semua fitur',
      onPressed: null,
    )));
    await t.tap(find.byType(ProIconButton));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('AiSparkleIcon: aktif beranimasi, mati diam, kurangi-animasi patuh', (t) async {
    await t.pumpWidget(_wrap(const AiSparkleIcon(on: true)));
    await t.pump(const Duration(milliseconds: 400));
    expect(t.hasRunningAnimations, isTrue);

    await t.pumpWidget(_wrap(const AiSparkleIcon(on: false)));
    await t.pumpAndSettle();
    expect(t.hasRunningAnimations, isFalse);

    await t.pumpWidget(_wrap(const AiSparkleIcon(on: true), reduce: true));
    await t.pump(const Duration(milliseconds: 400));
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('AiSparkleIcon menampilkan semua status Copilot tanpa galat', (t) async {
    for (final activity in CopilotIconActivity.values) {
      await t.pumpWidget(_wrap(AiSparkleIcon(activity: activity)));
      await t.pump(const Duration(milliseconds: 100));
      expect(t.takeException(), isNull, reason: '$activity');
    }
  });

  testWidgets('PowerGlyph tampil untuk ON dan OFF tanpa galat', (t) async {
    await t.pumpWidget(_wrap(const PowerGlyph(on: true)));
    await t.pumpAndSettle();
    await t.pumpWidget(_wrap(const PowerGlyph(on: false)));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('AiOrbFab: tanpa tombol on/off, ketuk membuka AI', (t) async {
    final h = t.ensureSemantics();
    SharedPreferences.setMockInitialValues({});
    final app = AppState(); // tanpa init(): tidak menyentuh platform
    var opened = 0;
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: _wrap(AiOrbFab(onOpen: () => opened++), reduce: true),
    ));
    expect(app.copilotEnabled, isTrue);

    // Tidak ada lagi tombol daya mini di orb.
    expect(find.byTooltip('Matikan AI'), findsNothing);
    expect(find.byTooltip('Nyalakan AI'), findsNothing);
    expect(find.byType(PowerGlyph), findsNothing);

    await t.tap(find.bySemanticsLabel('Tanya AI'));
    await t.pumpAndSettle();
    expect(opened, 1);

    // Tahan orb tidak mematikan AI (on/off hanya di Pengaturan).
    await t.longPress(find.bySemanticsLabel('Tanya AI'));
    await t.pumpAndSettle();
    expect(app.copilotEnabled, isTrue);
    h.dispose();
  });

  testWidgets('AiOrbFab: tidak tampil saat AI dimatikan di Pengaturan', (t) async {
    SharedPreferences.setMockInitialValues({});
    final app = AppState()..copilotEnabled = false;
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: _wrap(AiOrbFab(onOpen: () {}), reduce: true),
    ));
    expect(find.bySemanticsLabel('Tanya AI'), findsNothing);
    expect(find.byType(AiSparkleIcon), findsNothing);
  });
}
