import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/device_profile.dart';
import 'package:wrt_flutter/services/apply_profile.dart';
import 'package:wrt_flutter/services/ip_guard.dart';
import 'package:wrt_flutter/services/network_diagnostics.dart';

const jakarta = DeviceProfile(
  name: 'Pixel 8',
  ip: '192.168.1.10',
  location: 'Jakarta',
  email: 'saya@gmail.com',
  lat: -6.2088,
  lng: 106.8456,
);

DeviceProfile withIp(String ip) => DeviceProfile(
      name: jakarta.name,
      ip: ip,
      location: jakarta.location,
      email: jakarta.email,
      lat: jakarta.lat,
      lng: jakarta.lng,
    );

void main() {
  ApplyItem? exitOf(DeviceProfile p, IpResult? r) =>
      deviceExitItem(profile: p, exit: r);

  group('deviceExitItem', () {
    test('belum diukur: tidak ada butir', () {
      expect(exitOf(jakarta, null), isNull);
    });
    test('gagal diukur: info, pemeriksaan dilewati', () {
      final i = exitOf(jakarta, const IpResult(error: 'offline'))!;
      expect(i.target, kDeviceExitTarget);
      expect(i.status, ApplyStatus.info);
      expect(i.detail, contains('offline'));
    });
    test('IP kunci publik beda dari IP ponsel: butuh tindakan', () {
      final p = withIp('203.0.113.7');
      final i = exitOf(p, const IpResult(ip: '198.51.100.9', country: 'ID'))!;
      expect(i.status, ApplyStatus.needsAction);
      expect(i.detail, contains('berbeda dari IP kunci'));
    });
    test('IP kunci publik sama dengan IP ponsel: sesuai', () {
      final p = withIp('203.0.113.7');
      final i = exitOf(p, const IpResult(ip: '203.0.113.7', country: 'ID'))!;
      expect(i.status, ApplyStatus.info);
      expect(i.detail, isNot(contains('berbeda')));
    });
    test('lokasi Indonesia tetapi IP ponsel dari negara lain: butuh tindakan', () {
      final i = exitOf(jakarta, const IpResult(ip: '198.51.100.9', country: 'US'))!;
      expect(i.status, ApplyStatus.needsAction);
      expect(i.detail, contains('tidak cocok dengan lokasi tiruan'));
    });
    test('lokasi dan IP Indonesia: tidak ada peringatan', () {
      final i = exitOf(jakarta, const IpResult(ip: '198.51.100.9', country: 'ID'))!;
      expect(i.status, ApplyStatus.info);
    });
    test('buildApplyReport menyertakan butir jaringan ponsel', () {
      final r = buildApplyReport(
        profile: jakarta,
        gps: GpsOutcome.active,
        proxyActive: false,
        deviceExit: const IpResult(ip: '198.51.100.9', country: 'US'),
      );
      expect(r.items.where((i) => i.target == kDeviceExitTarget), hasLength(1));
      expect(r.hasNeedsAction, isTrue);
    });
    test('tanpa deviceExit: laporan seperti sebelumnya', () {
      final r = buildApplyReport(
        profile: jakarta,
        gps: GpsOutcome.active,
        proxyActive: false,
      );
      expect(r.items.any((i) => i.target == kDeviceExitTarget), isFalse);
    });
  });

  group('measureDeviceExitIp', () {
    test('membaca trace tanpa proxy', () async {
      final r = await measureDeviceExitIp(
        trace: (p) async {
          expect(p, '');
          return 'ip=198.51.100.9\nloc=ID\ncolo=CGK\n';
        },
      );
      expect(r.ok, isTrue);
      expect(r.country, 'ID');
    });
    test('galat jaringan menjadi IpResult.error, tidak melempar', () async {
      final r = await measureDeviceExitIp(
        trace: (p) async => throw Exception('putus'),
      );
      expect(r.ok, isFalse);
      expect(r.error, contains('putus'));
    });
  });
}
