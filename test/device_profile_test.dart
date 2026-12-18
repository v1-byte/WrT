import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wrt_flutter/models/device_profile.dart';
import 'package:wrt_flutter/models/identity_profile.dart';
import 'package:wrt_flutter/providers/app_state.dart';
import 'package:wrt_flutter/screens/device_profile_screen.dart';
import 'package:wrt_flutter/services/device_profile_service.dart';

void main() {
  const full = DeviceProfile(
    name: 'Pixel 8',
    ip: '192.168.1.10',
    location: 'Jakarta',
    email: 'saya@gmail.com',
  );

  test('profil kosong belum lengkap', () {
    expect(DeviceProfile.empty.isComplete, isFalse);
  });

  test('profil lengkap dan valid', () {
    expect(full.isComplete, isTrue);
  });

  test('satu kolom kosong = belum lengkap', () {
    expect(const DeviceProfile(name: ' ', ip: '1.2.3.4', location: 'x', email: 'a@b.co').isComplete, isFalse);
    expect(const DeviceProfile(name: 'x', ip: '1.2.3.4', location: '', email: 'a@b.co').isComplete, isFalse);
  });

  test('validasi nama, IP, dan email', () {
    expect(DeviceProfile.nameError('Pixel 8'), isNull);
    expect(DeviceProfile.nameError('();'), isNotNull); // habis setelah dibersihkan
    expect(DeviceProfile.ipError('10.0.0.1'), isNull);
    expect(DeviceProfile.ipError('::1'), isNull);
    expect(DeviceProfile.ipError('300.1.1.1'), isNotNull);
    expect(DeviceProfile.ipError('abc'), isNotNull);
    expect(DeviceProfile.emailError('a@b.com'), isNull);
    expect(DeviceProfile.emailError('a@b'), isNotNull);
  });

  test('JSON bolak-balik (dengan dan tanpa koordinat) dan teks rusak', () {
    final back = DeviceProfile.fromJsonString(
        full.withCoords(-6.2, 106.8).toJsonString());
    expect(back.name, 'Pixel 8');
    expect(back.lat, -6.2);
    expect(back.lng, 106.8);
    expect(DeviceProfile.fromJsonString(full.toJsonString()).hasCoords, isFalse);
    expect(DeviceProfile.fromJsonString('bukan json').isComplete, isFalse);
    expect(DeviceProfile.fromJsonString(null).isComplete, isFalse);
  });

  group('dipakai WebView', () {
    const base = IdentityProfile(id: 'p', userAgent: 'UA-Lama/1.0');

    test('lengkap: nama jadi model di UA dan UA manual dikosongkan', () {
      final p = full.applyTo(base);
      expect(p.deviceModel, 'Pixel 8');
      expect(p.userAgent, '');
      expect(p.effectiveUserAgent, contains('(Linux; Android 14; Pixel 8)'));
    });

    test('belum lengkap: profil identitas tidak diubah', () {
      final p = DeviceProfile.empty.applyTo(base);
      expect(p.effectiveUserAgent, 'UA-Lama/1.0');
    });

    test('webLocation hanya bila lengkap dan koordinat ada', () {
      expect(full.webLocation, isNull);
      final loc = full.withCoords(-6.2, 106.8).webLocation!;
      expect(loc.name, 'Jakarta');
      expect(loc.lat, -6.2);
      expect(loc.lng, 106.8);
      expect(const DeviceProfile(location: 'x', lat: 1, lng: 2).webLocation,
          isNull);
    });
  });

  test('resolveLocation mengerti koordinat tanpa internet', () async {
    final c = await DeviceProfileService.resolveLocation('-6.2088, 106.8456');
    expect(c, (-6.2088, 106.8456));
  });

  test('service menyimpan dan membaca (spasi dibuang, koordinat ikut)', () async {
    SharedPreferences.setMockInitialValues({});
    final s = DeviceProfileService();
    expect((await s.load()).isComplete, isFalse);
    await s.save(const DeviceProfile(
      name: ' Pixel 8 ',
      ip: ' 192.168.1.10',
      location: 'Jakarta ',
      email: ' saya@gmail.com',
      lat: -6.2,
      lng: 106.8,
    ));
    final p = await s.load();
    expect(p.name, 'Pixel 8');
    expect(p.ip, '192.168.1.10');
    expect(p.isComplete, isTrue);
    expect(p.lat, -6.2);
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    Future<(double, double)?> Function(String) resolve,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AppState(), // tanpa init(): tidak menyentuh platform
        child: MaterialApp(
          // applyOnSave: false = tes tidak memanggil platform native (GPS/VPN)
          home: DeviceProfileScreen(resolveLocation: resolve, applyOnSave: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapSave(WidgetTester tester) async {
    final save = find.text('Simpan');
    await tester.scrollUntilVisible(
      save,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(save);
  }

  testWidgets('isi semua kolom lalu Simpan menampilkan profil dan menyimpan ke AppState',
      (tester) async {
    await pumpScreen(tester, (_) async => (-6.2, 106.8));

    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(4));
    await tester.enterText(fields.at(0), 'Pixel 8');
    await tester.enterText(fields.at(1), '192.168.1.10');
    await tester.enterText(fields.at(2), 'Jakarta');
    await tester.enterText(fields.at(3), 'saya@gmail.com');
    await tapSave(tester);
    await tester.pumpAndSettle();

    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Pixel 8'), findsOneWidget);
    expect(find.text('192.168.1.10'), findsOneWidget);
    expect(find.text('Jakarta'), findsOneWidget);
    expect(find.text('saya@gmail.com'), findsOneWidget);

    final state = tester.element(find.byType(DeviceProfileScreen))
        .read<AppState>();
    expect(state.deviceProfile.isComplete, isTrue);
    expect(state.deviceProfile.webLocation, isNotNull);
  });

  testWidgets('koordinat tidak ditemukan: profil tetap tersimpan tanpa lokasi web',
      (tester) async {
    await pumpScreen(tester, (_) async => null);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Pixel 8');
    await tester.enterText(fields.at(1), '192.168.1.10');
    await tester.enterText(fields.at(2), 'Tempat Antah Berantah');
    await tester.enterText(fields.at(3), 'saya@gmail.com');
    await tapSave(tester);
    await tester.pumpAndSettle();

    final state = tester.element(find.byType(DeviceProfileScreen))
        .read<AppState>();
    expect(state.deviceProfile.isComplete, isTrue);
    expect(state.deviceProfile.webLocation, isNull);
  });

  testWidgets('kolom kosong: tetap di form dan tampil galat', (tester) async {
    await pumpScreen(tester, (_) async => null);

    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();

    expect(find.text('Nama perangkat wajib diisi'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(4));
  });
}
