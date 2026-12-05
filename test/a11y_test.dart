import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/screens/leak_score_screen.dart';
import 'package:wrt_flutter/theme/app_theme.dart';

void main() {
  testWidgets('cincin skor terbaca sebagai satu kalimat', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(
      theme: buildAppTheme(const Color(0xFF1565C0), Brightness.light),
      home: const Scaffold(body: Center(child: ScoreRing(score: 82, grade: 'B'))),
    ));
    expect(find.bySemanticsLabel('Skor kebocoran 82 dari 100, nilai B'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('cincin skor tidak meluap dengan teks besar', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildAppTheme(const Color(0xFF1565C0), Brightness.light),
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: const Scaffold(body: Center(child: ScoreRing(score: 100, grade: 'A'))),
      ),
    ));
    expect(t.takeException(), isNull);
  });
}
