import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/theme/app_theme.dart';
import 'package:wrt_flutter/widgets/pro_icons.dart';

void main() {
  test('squircle: sudut continuous dengan garis tepi yang diberikan', () {
    final s = squircle(20, side: const BorderSide(width: 2));
    expect(s, isA<ContinuousRectangleBorder>());
    expect((s as ContinuousRectangleBorder).side.width, 2);
  });

  test('tema memakai squircle untuk kartu dan dialog', () {
    final t = buildAppTheme(const Color(0xFFFF8A1F), Brightness.dark);
    expect(t.cardTheme.shape, isA<ContinuousRectangleBorder>());
    expect(t.dialogTheme.shape, isA<ContinuousRectangleBorder>());
  });

  testWidgets('proGradient aktif memakai 3 titik warna, nonaktif netral',
      (t) async {
    late LinearGradient on, off;
    await t.pumpWidget(MaterialApp(
      theme: buildAppTheme(const Color(0xFFFF8A1F), Brightness.dark),
      home: Builder(builder: (c) {
        on = proGradient(c);
        off = proGradient(c, active: false);
        return const SizedBox();
      }),
    ));
    expect(on.colors.length, 3);
    expect(off.colors.first, off.colors.last);
  });

  testWidgets('GradientIcon aktif tampil tanpa galat', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildAppTheme(const Color(0xFFFF8A1F), Brightness.dark),
      home: const Scaffold(body: GradientIcon(Icons.shield)),
    ));
    expect(find.byIcon(Icons.shield), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
