import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wrt_flutter/models/device_profile.dart';
import 'package:wrt_flutter/models/identity_profile.dart';
import 'package:wrt_flutter/services/profile_service.dart';

void main() {
  group('IdentityProfile.fromJson toleran', () {
    test('angka double/teks dan bool teks dibaca benar', () {
      final p = IdentityProfile.fromJson({
        'id': 'a',
        'screenWidth': 412.0,
        'screenHeight': '915',
        'cores': 8.0,
        'blockWebRtc': 'false',
      });
      expect(p.screenWidth, 412);
      expect(p.screenHeight, 915);
      expect(p.cores, 8);
      expect(p.blockWebRtc, isFalse);
    });

    test('tipe salah memakai nilai bawaan, tidak melempar galat', () {
      final p = IdentityProfile.fromJson({
        'id': 5,
        'name': ['x'],
        'timezone': 7,
        'memoryGb': 'banyak',
        'javaScriptEnabled': 1,
      });
      expect(p.id, 'default');
      expect(p.name, 'Default');
      expect(p.timezone, 'Asia/Jakarta');
      expect(p.memoryGb, 8);
      expect(p.javaScriptEnabled, isTrue);
    });
  });

  group('validasi & sanitized', () {
    test('isValidTimezone', () {
      for (final ok in [
        'Asia/Jakarta',
        'America/Argentina/Buenos_Aires',
        'America/Port-au-Prince',
        'Etc/GMT+5',
        'UTC',
      ]) {
        expect(IdentityProfile.isValidTimezone(ok), isTrue, reason: ok);
      }
      for (final bad in ['', 'abc', 'Asia/Jakarta; alert(1)', 'Asia//Jakarta']) {
        expect(IdentityProfile.isValidTimezone(bad), isFalse, reason: bad);
      }
    });

    test('sanitized: zona waktu/bahasa tidak valid kembali ke bawaan', () {
      final p = const IdentityProfile(
        id: 'a',
        timezone: 'bukan zona',
        language: 'x',
        canvasSeed: -5,
      ).sanitized();
      expect(p.timezone, 'Asia/Jakarta');
      expect(p.language, 'id-ID');
      expect(p.canvasSeed, 0);
    });

    test('sanitized: zona waktu dan bahasa yang valid dipertahankan', () {
      final p = const IdentityProfile(
        id: 'a',
        timezone: 'Europe/Paris',
        language: 'fr-FR',
      ).sanitized();
      expect(p.timezone, 'Europe/Paris');
      expect(p.language, 'fr-FR');
    });
  });

  group('ProfileService.loadAll', () {
    test('entri rusak dilewati, id ganda dibuang', () async {
      final good = const IdentityProfile(id: 'a', name: 'A').toJsonString();
      SharedPreferences.setMockInitialValues({
        'wrt_profiles': ['{rusak', good, good, 'null'],
      });
      final all = await ProfileService().loadAll();
      expect(all.length, 1);
      expect(all.single.id, 'a');
    });

    test('semua entri rusak: dibuat profil bawaan', () async {
      SharedPreferences.setMockInitialValues({
        'wrt_profiles': ['{rusak', '[]'],
      });
      final all = await ProfileService().loadAll();
      expect(all.length, 1);
      expect(all.single.id, 'default');
    });
  });

  group('ProfileService.create / update', () {
    test('profil baru diberi nama unik', () async {
      SharedPreferences.setMockInitialValues({});
      final svc = ProfileService();
      final a = await svc.create();
      final b = await svc.create();
      final c = await svc.create();
      expect({a.name, b.name, c.name}.length, 3);
      expect(b.name, 'Profil Baru 2');
    });

    test('update profil yang sudah tidak ada melempar galat', () async {
      SharedPreferences.setMockInitialValues({});
      expect(
        () => ProfileService().update(const IdentityProfile(id: 'hilang')),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('DeviceProfile.fromJson toleran', () {
    test('kolom bertipe salah tidak membuang seluruh profil', () {
      final p = DeviceProfile.fromJson({
        'name': 'Pixel 8',
        'ip': 123,
        'location': 'Jakarta',
        'email': 'a@b.co',
        'lat': '-6.2',
        'lng': 106.8,
      });
      expect(p.name, 'Pixel 8');
      expect(p.ip, '');
      expect(p.lat, -6.2);
      expect(p.lng, 106.8);
    });

    test('koordinat di luar jangkauan atau tidak berpasangan dibuang', () {
      expect(DeviceProfile.fromJson({'lat': 95, 'lng': 10}).hasCoords, isFalse);
      expect(DeviceProfile.fromJson({'lat': 10, 'lng': 200}).hasCoords, isFalse);
      expect(DeviceProfile.fromJson({'lat': 10}).hasCoords, isFalse);
      expect(DeviceProfile.fromJson({'lat': 10, 'lng': 20}).hasCoords, isTrue);
    });
  });
}
