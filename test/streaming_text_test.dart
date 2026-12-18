import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/streaming_text.dart';

Widget _wrap(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: child),
      ),
    );

/// Semua teks yang tergambar, digabung dari seluruh span.
String _plain(WidgetTester t) {
  final st = t.widget<SelectableText>(find.byType(SelectableText));
  return st.textSpan!.toPlainText();
}

void main() {
  group('splitTokens', () {
    test('gabungan token sama dengan teks asli', () {
      const s = 'Halo  dunia,\napa kabar? ';
      expect(splitTokens(s).join(), s);
    });
    test('kosong menghasilkan daftar kosong', () {
      expect(splitTokens(''), isEmpty);
    });
    test('satu kata per token dengan spasinya', () {
      expect(splitTokens('a bb ccc'), ['a ', 'bb ', 'ccc']);
    });
  });

  group('fadeAlpha', () {
    test('0 di awal, 1 di akhir, naik di antaranya', () {
      expect(fadeAlpha(0, 300), 0);
      expect(fadeAlpha(300, 300), 1);
      expect(fadeAlpha(999, 300), 1);
      final mid = fadeAlpha(150, 300);
      expect(mid, inExclusiveRange(0, 1));
      expect(fadeAlpha(200, 300), greaterThan(mid));
    });
  });

  group('dotWave', () {
    test('selalu di 0..1 dan titik berbeda punya fase berbeda', () {
      for (var i = 0; i < 100; i++) {
        final t = i / 100;
        for (var d = 0; d < 3; d++) {
          expect(dotWave(t, d), inInclusiveRange(0, 1));
        }
      }
      expect(dotWave(0.1, 0), isNot(dotWave(0.1, 2)));
    });
  });

  group('FadeInText', () {
    testWidgets('teks awal tampil langsung dan utuh', (t) async {
      await t.pumpWidget(
          _wrap(const FadeInText(text: 'halo dunia', animate: true)));
      expect(_plain(t), 'halo dunia');
    });

    testWidgets('kata baru memudar lalu selesai dan ticker berhenti',
        (t) async {
      await t.pumpWidget(_wrap(const FadeInText(text: 'halo ', animate: true)));
      await t.pumpWidget(
          _wrap(const FadeInText(text: 'halo dunia baru', animate: true)));
      await t.pump(const Duration(milliseconds: 100));
      expect(_plain(t), 'halo dunia baru');
      await t.pumpAndSettle(); // menggantung bila ticker tidak berhenti
      expect(_plain(t), 'halo dunia baru');
      expect(t.takeException(), isNull);
    });

    testWidgets('tanpa animate: tidak ada animasi berjalan', (t) async {
      await t.pumpWidget(_wrap(const FadeInText(text: 'a ')));
      await t.pumpWidget(_wrap(const FadeInText(text: 'a b c')));
      await t.pumpAndSettle();
      expect(_plain(t), 'a b c');
    });

    testWidgets('animasi dimatikan: tampil biasa', (t) async {
      await t.pumpWidget(
          _wrap(const FadeInText(text: 'a ', animate: true), reduce: true));
      await t.pumpWidget(
          _wrap(const FadeInText(text: 'a b c', animate: true), reduce: true));
      await t.pumpAndSettle();
      expect(_plain(t), 'a b c');
    });

    testWidgets('teks diganti total tidak error', (t) async {
      await t.pumpWidget(_wrap(const FadeInText(text: 'satu dua', animate: true)));
      await t.pumpWidget(_wrap(const FadeInText(text: 'lain', animate: true)));
      await t.pumpAndSettle();
      expect(_plain(t), 'lain');
      expect(t.takeException(), isNull);
    });
  });

  group('TypingDots', () {
    testWidgets('berjalan tanpa error', (t) async {
      await t.pumpWidget(_wrap(const TypingDots(color: Colors.blue)));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(t.takeException(), isNull);
    });

    testWidgets('animasi dimatikan: bisa settle', (t) async {
      await t.pumpWidget(
          _wrap(const TypingDots(color: Colors.blue), reduce: true));
      await t.pumpAndSettle();
    });
  });
}
