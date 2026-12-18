import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/shimmer.dart';

Widget _wrap(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: child),
      ),
    );

void main() {
  testWidgets('AppGridSkeleton: menampilkan kotak kerangka', (t) async {
    await t.pumpWidget(_wrap(const AppGridSkeleton(mainAxisExtent: 128)));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(GridView), findsOneWidget);
    expect(find.byType(ShaderMask), findsWidgets);
  });

  testWidgets('Shimmer: dengan Hapus animasi tidak ada ShaderMask/animasi',
      (t) async {
    await t.pumpWidget(_wrap(
      const AppGridSkeleton(mainAxisExtent: 128),
      reduce: true,
    ));
    await t.pumpAndSettle(); // menggantung bila ada animasi berulang
    expect(find.byType(ShaderMask), findsNothing);
  });

  testWidgets('Shimmer: dibuang bersih saat dilepas', (t) async {
    await t.pumpWidget(_wrap(const Shimmer(child: SizedBox(width: 40, height: 40))));
    await t.pump(const Duration(milliseconds: 200));
    await t.pumpWidget(_wrap(const SizedBox()));
    await t.pumpAndSettle();
  });
}
