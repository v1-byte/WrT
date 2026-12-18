import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/screens/leak_score_screen.dart';
import 'package:wrt_flutter/theme/app_theme.dart';

void main() {
  testWidgets('cincin skor terbaca sebagai satu kalimat', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(
      theme: buildAppTheme(const Color(0xFFF26B0F), Brightness.light),
      home: const Scaffold(body: Center(child: ScoreRing(score: 82, grade: 'B'))),
    ));
    expect(find.bySemanticsLabel('Skor kebocoran 82 dari 100, nilai B'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('cincin skor tidak meluap dengan teks besar', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildAppTheme(const Color(0xFFF26B0F), Brightness.light),
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: const Scaffold(body: Center(child: ScoreRing(score: 100, grade: 'A'))),
      ),
    ));
    expect(t.takeException(), isNull);
  });

  for (final b in [Brightness.light, Brightness.dark]) {
    testWidgets('tombol dan kolom bertema ($b) tetap >= 48 dp dan tampil', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: buildAppTheme(const Color(0xFFF26B0F), b),
        home: Scaffold(
          body: Column(children: [
            FilledButton(onPressed: () {}, child: const Text('Isi')),
            FilledButton(onPressed: null, child: Text('Mati')),
            OutlinedButton(onPressed: () {}, child: const Text('Garis')),
            TextButton(onPressed: () {}, child: const Text('Teks')),
            const TextField(
              decoration: InputDecoration(
                labelText: 'Nama',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.person),
              ),
            ),
            const TextField(
              decoration: InputDecoration(labelText: 'Salah', errorText: 'Wajib diisi'),
            ),
          ]),
        ),
      ));
      for (final f in [find.byType(FilledButton).first, find.byType(OutlinedButton), find.byType(TextButton)]) {
        expect(t.getSize(f).height, greaterThanOrEqualTo(48));
      }
      await t.tap(find.byType(TextField).first);
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
    });
  }
}
