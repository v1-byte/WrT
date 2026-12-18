import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/device_profile.dart';
import 'package:wrt_flutter/models/identity_profile.dart';
import 'package:wrt_flutter/models/saved_location.dart';
import 'package:wrt_flutter/services/fingerprint_script.dart';

void main() {
  const base = IdentityProfile(id: 'p');
  const device = DeviceProfile(
    name: 'SM-S918B',
    ip: '192.168.1.10',
    location: 'Jakarta',
    email: 'saya@gmail.com',
  );

  test('profil perangkat lengkap: model masuk ke skrip yang disuntik', () {
    final p = device.applyTo(base).sanitized();
    final js = FingerprintScript.build(p);
    expect(js, contains('SM-S918B'));
    expect(js, contains('userAgentData'));
  });

  test('skrip aman dipasang berulang (penjaga __wrtFp)', () {
    final js = FingerprintScript.build(base);
    expect(js, contains('__wrtFp'));
  });

  test('mode desktop: UA dan platform override dipakai, bukan UA ponsel', () {
    final p = device.applyTo(base).sanitized();
    final js = FingerprintScript.build(
      p,
      uaOverride: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/121.0.0.0',
      platformOverride: 'Win32',
    );
    expect(js, contains('Windows NT 10.0'));
    expect(js, contains('Win32'));
    expect(js, isNot(contains('SM-S918B')));
  });

  test('profil perangkat belum lengkap: model tidak disuntik', () {
    const partial = DeviceProfile(name: 'SM-S918B');
    final p = partial.applyTo(base).sanitized();
    expect(FingerprintScript.build(p), isNot(contains('SM-S918B')));
  });

  test('zona waktu dihitung dari zona IANA (bukan angka tetap)', () {
    final js = FingerprintScript.build(
      base.copyWith(timezone: 'America/New_York'),
    );
    expect(js, contains('America/New_York'));
    expect(js, contains('formatToParts'));
    expect(js, contains('getHours'));
  });

  test('geolokasi: posisi bergeser sedikit tiap pembacaan', () {
    final js = FingerprintScript.buildGeo(
      const ActiveLocation(name: 'Jakarta', lat: -6.2088, lng: 106.8456),
    );
    expect(js, contains('-6.2088000'));
    expect(js, contains('106.8456000'));
    expect(js, contains('gauss'));
    expect(js, contains('toJSON'));
  });
}
