import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/launch_boot.dart';

Widget _app({bool reduce = false, required void Function(BuildContext) onReady}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: Scaffold(
        body: Builder(builder: (c) {
          onReady(c);
          return const SizedBox.expand();
        }),
      ),
    ),
  );
}

void main() {
  testWidgets('LaunchBoot: dengan Hapus animasi tidak menampilkan apa pun',
      (t) async {
    LaunchBoot? boot;
    await t.pumpWidget(_app(
      reduce: true,
      onReady: (c) => boot ??= LaunchBoot.show(c, appName: 'Uji'),
    ));
    expect(boot, isNull);
  });

  testWidgets('LaunchBoot: tampil, memutar log, lalu hilang saat ditutup',
      (t) async {
    late BuildContext ctx;
    await t.pumpWidget(_app(onReady: (c) => ctx = c));
    final boot = LaunchBoot.show(ctx, appName: 'Peta Uji')!;
    await t.pump();
    expect(find.text('Peta Uji'), findsOneWidget);

    final played = boot.play();
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
    await played;
    expect(find.textContaining('Membuka aplikasi'), findsOneWidget);

    final closed = boot.close();
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await closed;
    expect(find.text('Peta Uji'), findsNothing);
    await boot.close(); // aman dipanggil dua kali
  });
}
