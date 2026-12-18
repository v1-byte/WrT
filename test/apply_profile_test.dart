import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/device_profile.dart';
import 'package:wrt_flutter/services/apply_profile.dart';

void main() {
  const base = DeviceProfile(
    name: 'Pixel 8',
    ip: '192.168.1.10',
    location: 'Jakarta',
    email: 'saya@gmail.com',
    lat: -6.2088,
    lng: 106.8456,
  );

  ApplyItem item(ApplyReport r, String startsWith) =>
      r.items.firstWhere((i) => i.target.startsWith(startsWith));

  test('profil belum lengkap: hanya satu butir yang meminta melengkapi', () {
    final r = buildApplyReport(
      profile: DeviceProfile.empty,
      gps: GpsOutcome.skipped,
      proxyActive: false,
    );
    expect(r.items, hasLength(1));
    expect(r.items.single.status, ApplyStatus.needsAction);
    expect(r.hasNeedsAction, isTrue);
  });

  test('GPS aktif: WRT Web dan GPS sistem sama-sama diterapkan', () {
    final r = buildApplyReport(
        profile: base, gps: GpsOutcome.active, proxyActive: false);
    expect(item(r, 'WRT Web').status, ApplyStatus.applied);
    expect(item(r, 'WRT Droid').status, ApplyStatus.applied);
    expect(r.hasNeedsAction, isFalse);
    expect(r.summary, '2 diterapkan');
  });

  test('WRT belum dipilih sebagai app lokasi tiruan: butuh tindakan', () {
    final r = buildApplyReport(
        profile: base, gps: GpsOutcome.notSelected, proxyActive: false);
    final gps = item(r, 'WRT Droid');
    expect(gps.status, ApplyStatus.needsAction);
    expect(gps.detail, contains('Opsi pengembang'));
    expect(r.summary, '1 diterapkan, 1 butuh tindakan');
  });

  test('GPS gagal: pesan galat ikut tampil', () {
    final r = buildApplyReport(
      profile: base,
      gps: GpsOutcome.failed,
      gpsError: 'izin ditolak',
      proxyActive: false,
    );
    final gps = item(r, 'WRT Droid');
    expect(gps.status, ApplyStatus.needsAction);
    expect(gps.detail, contains('izin ditolak'));
  });

  test('koordinat belum ada: lokasi diminta diperbaiki, GPS tidak dicoba', () {
    final r = buildApplyReport(
      profile: base.withCoords(null, null),
      gps: GpsOutcome.skipped,
      proxyActive: false,
    );
    expect(item(r, 'Lokasi').status, ApplyStatus.needsAction);
    expect(r.items.where((i) => i.target.startsWith('WRT Droid')), isEmpty);
  });

  group('IP', () {
    test('IP pribadi: hanya catatan, IP jaringan tetap', () {
      final r = buildApplyReport(
          profile: base, gps: GpsOutcome.active, proxyActive: false);
      expect(item(r, 'IP').detail, contains('IP jaringan'));
    });

    test('IP publik tanpa proxy: dijelaskan sebagai kunci, bukan pengubah IP', () {
      final r = buildApplyReport(
        profile: DeviceProfile(
          name: base.name,
          ip: '203.0.113.7',
          location: base.location,
          email: base.email,
          lat: base.lat,
          lng: base.lng,
        ),
        gps: GpsOutcome.active,
        proxyActive: false,
      );
      final ip = item(r, 'IP');
      expect(ip.status, ApplyStatus.info);
      expect(ip.detail, contains('kunci'));
      expect(ip.detail, contains('proxy'));
    });

    test('proxy aktif: dijelaskan hanya berlaku di WRT Web', () {
      final r = buildApplyReport(
          profile: base, gps: GpsOutcome.active, proxyActive: true);
      expect(item(r, 'IP').detail, contains('Aplikasi lain tetap'));
    });
  });

  test('laporan membawa hasil GPS (dipakai WRT Droid untuk gerbang buka app)', () {
    for (final g in GpsOutcome.values) {
      final r = buildApplyReport(profile: base, gps: g, proxyActive: false);
      expect(r.gps, g);
      expect(r.gpsActive, g == GpsOutcome.active);
    }
    // profil belum lengkap: tidak pernah dianggap aktif
    final empty = buildApplyReport(
      profile: DeviceProfile.empty,
      gps: GpsOutcome.active,
      proxyActive: false,
    );
    expect(empty.gpsActive, isFalse);
  });

  test('batas yang tidak bisa dijangkau selalu dijelaskan', () {
    for (final g in GpsOutcome.values) {
      final r = buildApplyReport(profile: base, gps: g, proxyActive: false);
      expect(item(r, 'Nama/model HP').status, ApplyStatus.notPossible);
      expect(item(r, 'APK berbasis web').status, ApplyStatus.notPossible);
    }
  });
}
