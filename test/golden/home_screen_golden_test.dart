import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wrt_flutter/providers/app_state.dart';
import 'package:wrt_flutter/screens/home_screen.dart';
import 'package:wrt_flutter/theme/app_theme.dart';

/// Tes golden layar utama (ponsel terang/gelap dan tablet lanskap).
///
/// Berkas acuan (*.png) dibuat otomatis pada eksekusi pertama bila belum ada,
/// lalu dibandingkan pada eksekusi berikutnya. Setelah mengubah tampilan
/// dengan sengaja: `flutter test --update-goldens test/golden`.
/// Font uji bawaan (Ahem) dipakai, jadi hasilnya sama di semua OS.

const _channel = MethodChannel('com.frostbyte.wrt/native');

void _mockNative() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, (call) async {
    switch (call.method) {
      case 'mockLocationStatus':
        return {'appSelected': false, 'active': false, 'status': 'Belum aktif'};
      case 'readinessStatus':
        return {'devOptions': true, 'appSelected': true, 'notifications': true, 'batteryExempt': true, 'sdk': 34};
      case 'networkStatus':
        return {'online': true, 'type': 'wifi', 'label': 'Wi‑Fi'};
      case 'overlayStatus':
        return {'active': false};
      case 'canDrawOverlays':
        return false;
      case 'getInitialSharedUrl':
        return null;
      default:
        return null;
    }
  });
}

Widget _app(Brightness b) => ChangeNotifierProvider(
      create: (_) => AppState()..copilotEnabled = false,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(const Color(0xFF1565C0), Brightness.light),
        darkTheme: buildAppTheme(const Color(0xFF90CAF9), Brightness.dark),
        themeMode: b == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        home: const HomeScreen(),
      ),
    );

Future<void> _golden(WidgetTester t, String name) async {
  final f = File('test/golden/goldens/$name.png');
  final firstRun = !f.existsSync();
  if (firstRun) autoUpdateGoldenFiles = true;
  try {
    await expectLater(find.byType(HomeScreen), matchesGoldenFile('goldens/$name.png'));
  } finally {
    if (firstRun) autoUpdateGoldenFiles = false;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'wrt_readiness_shown': true});
    _mockNative();
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  testWidgets('layar utama: ponsel terang', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(Brightness.light));
    await t.pump(const Duration(milliseconds: 300));
    await _golden(t, 'home_phone_light');
  });

  testWidgets('layar utama: ponsel gelap', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(Brightness.dark));
    await t.pump(const Duration(milliseconds: 300));
    await _golden(t, 'home_phone_dark');
  });

  testWidgets('layar utama: tablet lanskap memakai NavigationRail', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(Brightness.light));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await _golden(t, 'home_tablet_light');
  });

  testWidgets('layar utama: ponsel memakai NavigationBar', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(Brightness.light));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });
}
