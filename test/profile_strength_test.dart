import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/device_profile.dart';
import 'package:wrt_flutter/services/profile_strength.dart';

void main() {
  const good = DeviceProfile(
    name: 'Pixel 8',
    ip: '203.0.113.7',
    location: 'Jakarta',
    email: 'saya@gmail.com',
    lat: -6.2,
    lng: 106.8,
  );

  StrengthCheck check(ProfileStrength s, String title) =>
      s.checks.firstWhere((c) => c.title == title);

  test('profil belum lengkap: satu peringatan', () {
    final s = assessProfile(
      profile: DeviceProfile.empty,
      ipGuardOn: true,
      proxyActive: false,
      autoApply: true,
    );
    expect(s.total, 1);
    expect(s.okCount, 0);
    expect(s.allOk, isFalse);
  });

  test('semua beres: model dikenal, koordinat ada, kunci IP, otomatis', () {
    final s = assessProfile(
      profile: good,
      ipGuardOn: true,
      proxyActive: false,
      autoApply: true,
    );
    expect(s.allOk, isTrue);
    expect(s.okCount, s.total);
    expect(check(s, 'Model perangkat').detail, contains('412×915'));
  });

  test('model tak dikenal: peringatan dengan langkah perbaikan', () {
    final s = assessProfile(
      profile: DeviceProfile(
        name: 'Ponsel X1',
        ip: good.ip,
        location: good.location,
        email: good.email,
        lat: good.lat,
        lng: good.lng,
      ),
      ipGuardOn: true,
      proxyActive: false,
      autoApply: true,
    );
    final c = check(s, 'Model perangkat');
    expect(c.level, StrengthLevel.warn);
    expect(c.detail, contains('katalog'));
    expect(c.detail, contains('profil identitas'));
  });

  test('tanpa koordinat: lokasi diperingatkan', () {
    final s = assessProfile(
      profile: good.withCoords(null, null),
      ipGuardOn: true,
      proxyActive: false,
      autoApply: true,
    );
    expect(check(s, 'Lokasi').level, StrengthLevel.warn);
  });

  group('IP', () {
    test('IP publik tapi Penjaga IP mati: kunci tidak berlaku', () {
      final s = assessProfile(
        profile: good,
        ipGuardOn: false,
        proxyActive: false,
        autoApply: true,
      );
      final c = check(s, 'IP');
      expect(c.level, StrengthLevel.warn);
      expect(c.detail, contains('Penjaga IP'));
    });

    test('IP pribadi tanpa proxy: peringatan', () {
      final s = assessProfile(
        profile: DeviceProfile(
          name: good.name,
          ip: '192.168.1.10',
          location: good.location,
          email: good.email,
          lat: good.lat,
          lng: good.lng,
        ),
        ipGuardOn: true,
        proxyActive: false,
        autoApply: true,
      );
      expect(check(s, 'IP').level, StrengthLevel.warn);
    });

    test('proxy aktif: beres walau IP pribadi', () {
      final s = assessProfile(
        profile: DeviceProfile(
          name: good.name,
          ip: '192.168.1.10',
          location: good.location,
          email: good.email,
          lat: good.lat,
          lng: good.lng,
        ),
        ipGuardOn: false,
        proxyActive: true,
        autoApply: true,
      );
      expect(check(s, 'IP').level, StrengthLevel.ok);
    });
  });

  test('WRT Droid: belum otomatis -> peringatan', () {
    final s = assessProfile(
      profile: good,
      ipGuardOn: true,
      proxyActive: false,
      autoApply: false,
    );
    expect(check(s, 'WRT Droid').level, StrengthLevel.warn);
    expect(s.okCount, s.total - 1);
  });
}
