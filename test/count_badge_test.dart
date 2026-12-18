import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/count_badge.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: Center(child: child)));

void main() {
  test('formatBadgeCount memotong angka besar', () {
    expect(formatBadgeCount(0), '0');
    expect(formatBadgeCount(12), '12');
    expect(formatBadgeCount(99), '99');
    expect(formatBadgeCount(100), '99+');
    expect(formatBadgeCount(500, max: 999), '500');
    expect(formatBadgeCount(1200, max: 999), '999+');
  });

  testWidgets('CountBadge menampilkan angka dan menyembunyikannya saat nol', (t) async {
    await t.pumpWidget(_wrap(const CountBadge(count: 12, child: Icon(Icons.network_check))));
    expect(find.text('12'), findsOneWidget);
    expect(find.descendant(of: find.byType(CountBadge), matching: find.byType(Positioned)), findsOneWidget);

    await t.pumpWidget(_wrap(const CountBadge(count: 0, child: Icon(Icons.network_check))));
    expect(find.text('0'), findsNothing);
    expect(find.descendant(of: find.byType(CountBadge), matching: find.byType(Positioned)), findsNothing);
    expect(find.byIcon(Icons.network_check), findsOneWidget);
  });

  testWidgets('CountBadge: di atas 99 jadi 99+ dan tidak masuk pohon semantik', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(_wrap(const CountBadge(count: 150, child: Icon(Icons.network_check))));
    expect(find.text('99+'), findsOneWidget);
    expect(find.bySemanticsLabel('99+'), findsNothing);
    h.dispose();
  });
}
