import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/device_profile.dart';
import 'package:wrt_flutter/widgets/profile_avatar.dart';
import 'package:wrt_flutter/widgets/profile_summary.dart' show customProfileReady;

void main() {
  group('profileInitials', () {
    test('dua kata -> huruf pertama tiap kata', () {
      expect(profileInitials('Pixel 8 Pro'), 'P8');
      expect(profileInitials('  galaxy   s24 '), 'GS');
    });
    test('satu kata -> dua huruf pertama', () {
      expect(profileInitials('Redmi'), 'RE');
      expect(profileInitials('X'), 'X');
    });
    test('kosong -> kosong', () {
      expect(profileInitials(''), '');
      expect(profileInitials('   '), '');
    });
  });

  group('customProfileReady (lokasi & IP custom wajib)', () {
    const full = DeviceProfile(
      name: 'Pixel 8',
      ip: '203.0.113.7',
      location: 'Jakarta',
      email: 'a@b.co',
      lat: -6.2,
      lng: 106.8,
    );
    test('lengkap + koordinat -> siap', () {
      expect(customProfileReady(full), isTrue);
    });
    test('tanpa koordinat -> tidak siap', () {
      expect(customProfileReady(full.withCoords(null, null)), isFalse);
    });
    test('kosong -> tidak siap', () {
      expect(customProfileReady(DeviceProfile.empty), isFalse);
    });
  });

  testWidgets('ProfileAvatar tampil dan diam saat "Hapus animasi"',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (c, w) => MediaQuery(
          data: MediaQuery.of(c).copyWith(disableAnimations: true),
          child: w!,
        ),
        home: const Scaffold(
          body: Center(child: ProfileAvatar(name: 'Pixel 8', active: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('P8'), findsOneWidget);
  });
}
