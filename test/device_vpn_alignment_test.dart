import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/device_profile.dart';
import 'package:wrt_flutter/services/apply_profile.dart';
import 'package:wrt_flutter/services/network_diagnostics.dart';

// IP publik contoh (rentang dokumentasi), dipakai sebagai IP kunci profil.
const _keyed = DeviceProfile(
  name: 'Pixel 8',
  ip: '203.0.113.7',
  location: 'Jakarta',
  email: 'saya@gmail.com',
  lat: -6.2088,
  lng: 106.8456,
);

void main() {
  ApplyItem itemOf(ApplyReport r, String target) =>
      r.items.firstWhere((i) => i.target == target);

  group('penyamaan IP lewat VPN penuh', () {
    test('VPN menyala dan keluar dengan IP kunci: IP dijelaskan lewat VPN', () {
      final r = buildApplyReport(
        profile: _keyed,
        gps: GpsOutcome.active,
        proxyActive: true,
        deviceExit: const IpResult(ip: '203.0.113.7', country: 'ID'),
        vpnItem: const ApplyItem(
            kDeviceVpnTarget, ApplyStatus.applied, 'VPN penuh menyala.'),
        viaVpn: true,
      );
      expect(itemOf(r, 'IP').detail, contains('VPN penuh aktif'));
      expect(itemOf(r, kDeviceVpnTarget).status, ApplyStatus.applied);
      expect(
          itemOf(r, kDeviceExitTarget).status, isNot(ApplyStatus.needsAction));
      expect(r.hasNeedsAction, isFalse);
    });

    test('VPN gagal: butir VPN menjelaskan langkah dan IP ponsel ditandai', () {
      final r = buildApplyReport(
        profile: _keyed,
        gps: GpsOutcome.active,
        proxyActive: false,
        deviceExit: const IpResult(ip: '198.51.100.9', country: 'ID'),
        vpnItem: const ApplyItem(kDeviceVpnTarget, ApplyStatus.needsAction,
            'Belum ada proxy SOCKS5 yang terbukti keluar dengan IP kunci.'),
      );
      expect(itemOf(r, kDeviceVpnTarget).status, ApplyStatus.needsAction);
      expect(itemOf(r, kDeviceExitTarget).status, ApplyStatus.needsAction);
      expect(r.hasNeedsAction, isTrue);
    });

    test('tanpa vpnItem: laporan tetap seperti sebelumnya', () {
      final r = buildApplyReport(
        profile: _keyed,
        gps: GpsOutcome.active,
        proxyActive: false,
        deviceExit: const IpResult(ip: '203.0.113.7', country: 'ID'),
      );
      expect(r.items.any((i) => i.target == kDeviceVpnTarget), isFalse);
      expect(itemOf(r, 'IP').detail, contains('kunci'));
    });
  });
}
