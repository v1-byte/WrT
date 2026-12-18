import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/ip_guard.dart';

void main() {
  group('lockIpFor', () {
    test('profil lengkap, tanpa skenario: IP perangkat jadi kunci', () {
      expect(
        lockIpFor(scenarioActive: false, deviceComplete: true, deviceIp: '8.8.8.8'),
        '8.8.8.8',
      );
    });
    test('skenario aktif: tidak ada kunci (IP keluar memang IP proxy)', () {
      expect(
        lockIpFor(scenarioActive: true, deviceComplete: true, deviceIp: '8.8.8.8'),
        '',
      );
    });
    test('profil belum lengkap: tidak ada kunci', () {
      expect(
        lockIpFor(scenarioActive: false, deviceComplete: false, deviceIp: '8.8.8.8'),
        '',
      );
    });
  });

  group('kunci IP ikut ke proxy cadangan (failover)', () {
    test('cadangan dengan IP berbeda dari kunci: diblokir', () async {
      // Ini perilaku yang diperbaiki: sebelumnya expectedIp tidak dibawa.
      final v = await runIpGuard(
        proxy: '5.5.5.5:1080',
        expectedIp: '8.8.8.8',
        trace: (p) async => 'ip=9.9.9.9\nloc=SG\ncolo=SIN\n',
      );
      expect(v.allow, isFalse);
      expect(v.text, contains('berbeda dari IP kunci'));
    });
    test('cadangan dengan IP sama dengan kunci: diizinkan', () async {
      final v = await runIpGuard(
        proxy: '5.5.5.5:1080',
        expectedIp: '8.8.8.8',
        trace: (p) async => 'ip=8.8.8.8\nloc=US\ncolo=IAD\n',
      );
      expect(v.allow, isTrue);
    });
    test('tanpa kunci (skenario), cadangan apa pun yang bekerja diizinkan', () async {
      final v = await runIpGuard(
          proxy: '5.5.5.5:1080',
          expectedIp: lockIpFor(
              scenarioActive: true, deviceComplete: true, deviceIp: '8.8.8.8'),
          trace: (p) async => p.isEmpty
              ? 'ip=8.8.8.8\nloc=US\ncolo=IAD\n'
              : 'ip=9.9.9.9\nloc=SG\ncolo=SIN\n',
        );
      expect(v.allow, isTrue);
    });
  });
}
