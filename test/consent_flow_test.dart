import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wrt_flutter/screens/consent_screen.dart';
import 'package:wrt_flutter/screens/engine_preload_screen.dart';
import 'package:wrt_flutter/services/prefs_keys.dart';

/// Animasi dimatikan (seperti "Hapus animasi") supaya `pumpAndSettle` tidak
/// menunggu animasi berulang (napas, halo, kilau) yang memang tak pernah selesai.
Widget _app(Widget home) => MaterialApp(
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: home,
    );

void _smallScreen(WidgetTester t) {
  t.view.physicalSize = const Size(360, 520);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<void> _scrollToEnd(WidgetTester t) async {
  await t.drag(find.byType(ListView), const Offset(0, -4000));
  await t.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Persetujuan: peringatan tampil, langkah 1 dari 3', (t) async {
    await t.pumpWidget(_app(ConsentScreen(onAccepted: () {})));
    await t.pumpAndSettle();
    expect(find.text('WARNING'), findsOneWidget);
    expect(find.text(kConsentAiLine), findsOneWidget);
    expect(find.text('Persetujuan'), findsOneWidget);
    expect(find.text('Izin wajib'), findsOneWidget);
  });

  testWidgets('Persetujuan: kotak centang terkunci sampai teks digulir ke bawah',
      (t) async {
    _smallScreen(t);
    await t.pumpWidget(_app(ConsentScreen(onAccepted: () {})));
    await t.pumpAndSettle();
    expect(t.widget<Checkbox>(find.byType(Checkbox).first).onChanged, isNull);
    expect(find.text('Gulir sampai bawah untuk melanjutkan'), findsOneWidget);

    await _scrollToEnd(t);
    expect(t.widget<Checkbox>(find.byType(Checkbox).first).onChanged, isNotNull);
    expect(find.text('Gulir sampai bawah untuk melanjutkan'), findsNothing);
  });

  testWidgets('Persetujuan: tombol aktif hanya setelah gulir + 2 centang',
      (t) async {
    var accepted = false;
    await t.pumpWidget(_app(ConsentScreen(onAccepted: () => accepted = true)));
    await t.pumpAndSettle();
    await _scrollToEnd(t);

    FilledButton btn() => t.widget<FilledButton>(find.byType(FilledButton));
    expect(btn().onPressed, isNull);
    await t.tap(find.byType(Checkbox).at(0));
    await t.pump();
    expect(btn().onPressed, isNull); // baru satu centang
    await t.tap(find.byType(Checkbox).at(1));
    await t.pump();
    expect(btn().onPressed, isNotNull);

    await t.tap(find.byType(FilledButton));
    await t.pumpAndSettle();
    expect(accepted, true);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(PrefsKeys.consentAccepted), true);
  });

  testWidgets('Persetujuan: bagian bisa dilipat', (t) async {
    await t.pumpWidget(_app(ConsentScreen(onAccepted: () {})));
    await t.pumpAndSettle();
    expect(find.text('Internet & status jaringan'), findsOneWidget);
    await t.tap(find.text('Izin wajib'));
    await t.pumpAndSettle();
    expect(find.text('Internet & status jaringan'), findsNothing);
  });

  testWidgets('Persetujuan: mode baca tanpa centang, ada tombol Tutup', (t) async {
    await t.pumpWidget(_app(const ConsentScreen(readOnly: true)));
    await t.pumpAndSettle();
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('Tutup'), findsOneWidget);
  });

  test('consentPlainText memuat peringatan, izin, dan versi', () {
    final txt = consentPlainText();
    expect(txt, contains('WARNING'));
    expect(txt, contains(kConsentAiLine));
    expect(txt, contains('Versi persetujuan $kConsentVersion'));
  });

  test('consentPlainText memuat bagian data, koneksi, kendali, tanggung jawab',
      () {
    final txt = consentPlainText();
    for (final h in [
      'DATA DI PONSEL ANDA',
      'KONEKSI KE LAYANAN LUAR',
      'KENDALI ANDA',
      'TANGGUNG JAWAB DAN JAMINAN',
    ]) {
      expect(txt, contains(h));
    }
    expect(txt, contains('provider yang Anda pilih'));
  });

  testWidgets('Pra-muat: berjalan 15 detik lalu memanggil onReady', (t) async {
    var ready = false;
    var loaded = false;
    await t.pumpWidget(MaterialApp(
      home: EnginePreloadScreen(
        onReady: () => ready = true,
        loadApps: () async => loaded = true,
      ),
    ));
    await t.pump(const Duration(seconds: 14));
    expect(ready, false);
    expect(find.text('WRT ENGINE'), findsOneWidget);
    await t.pump(const Duration(seconds: 1, milliseconds: 100));
    await t.pump(const Duration(milliseconds: 500));
    expect(ready, true);
    expect(loaded, true);
  });
}
