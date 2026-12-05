import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/ip_guard.dart';
import 'package:wrt_flutter/services/network_diagnostics.dart';

String trace(String ip, [String loc = 'ID']) => 'ip=$ip\nloc=$loc\ncolo=CGK\n';

void main() {
  group('isPublicIp', () {
    test('IP publik', () {
      expect(isPublicIp('8.8.8.8'), isTrue);
      expect(isPublicIp('203.0.113.7'), isTrue);
      expect(isPublicIp('2606:4700:4700::1111'), isTrue);
    });
    test('IP pribadi / khusus bukan publik', () {
      for (final ip in [
        '192.168.1.10', '10.0.0.5', '172.16.0.1', '172.31.255.1', '127.0.0.1',
        '169.254.1.1', '100.64.0.1', '0.0.0.0', '224.0.0.1', '::1', 'fd00::1',
        'bukan-ip', '',
      ]) {
        expect(isPublicIp(ip), isFalse, reason: ip);
      }
    });
    test('172.32 sudah publik', () => expect(isPublicIp('172.32.0.1'), isTrue));
  });

  group('evaluateIpGuard', () {
    const direct = IpResult(ip: '1.1.1.1', country: 'ID');
    const proxied = IpResult(ip: '9.9.9.9', country: 'SG');

    test('tanpa proxy dan tanpa kunci: diizinkan', () {
      final v = evaluateIpGuard(proxy: '', direct: direct);
      expect(v.allow, isTrue);
    });
    test('proxy bekerja: diizinkan', () {
      final v = evaluateIpGuard(
          proxy: '1.2.3.4:8080', direct: direct, viaProxy: proxied);
      expect(v.allow, isTrue);
      expect(v.exitIp, '9.9.9.9');
      expect(v.exitCountry, 'SG');
    });
    test('proxy tidak mengubah IP: diblokir', () {
      final v = evaluateIpGuard(
          proxy: '1.2.3.4:8080', direct: direct, viaProxy: direct);
      expect(v.allow, isFalse);
      expect(v.text, contains('tidak mengubah IP'));
    });
    test('proxy mati: diblokir', () {
      final v = evaluateIpGuard(
        proxy: '1.2.3.4:8080',
        direct: direct,
        viaProxy: const IpResult(error: 'timeout'),
      );
      expect(v.allow, isFalse);
      expect(v.text, contains('timeout'));
    });
    test('kunci IP cocok: diizinkan', () {
      final v = evaluateIpGuard(
        proxy: '1.2.3.4:8080',
        viaProxy: proxied,
        expectedIp: '9.9.9.9',
      );
      expect(v.allow, isTrue);
    });
    test('kunci IP beda: diblokir', () {
      final v = evaluateIpGuard(
        proxy: '1.2.3.4:8080',
        viaProxy: proxied,
        expectedIp: '8.8.8.8',
      );
      expect(v.allow, isFalse);
      expect(v.text, contains('berbeda dari IP kunci'));
    });
    test('kunci IP tanpa proxy: IP langsung dibandingkan', () {
      expect(
        evaluateIpGuard(proxy: '', direct: direct, expectedIp: '1.1.1.1').allow,
        isTrue,
      );
      expect(
        evaluateIpGuard(proxy: '', direct: direct, expectedIp: '8.8.8.8').allow,
        isFalse,
      );
    });
    test('kunci IP tidak bisa diukur: diblokir', () {
      final v = evaluateIpGuard(
        proxy: '',
        direct: const IpResult(error: 'offline'),
        expectedIp: '8.8.8.8',
      );
      expect(v.allow, isFalse);
    });
    test('IP pribadi bukan kunci', () {
      final v = evaluateIpGuard(
        proxy: '',
        direct: direct,
        expectedIp: '192.168.1.10',
      );
      expect(v.allow, isTrue);
    });
  });

  group('runIpGuard', () {
    test('tanpa proxy dan tanpa kunci: tidak ada permintaan jaringan', () async {
      var calls = 0;
      final v = await runIpGuard(
        proxy: '',
        trace: (p) async {
          calls++;
          return trace('1.1.1.1');
        },
      );
      expect(v.allow, isTrue);
      expect(calls, 0);
    });
    test('proxy: IP langsung diukur dulu, lalu lewat proxy', () async {
      final order = <String>[];
      final v = await runIpGuard(
        proxy: '1.2.3.4:8080',
        trace: (p) async {
          order.add(p);
          return p.isEmpty ? trace('1.1.1.1') : trace('9.9.9.9', 'SG');
        },
      );
      expect(order, ['', '1.2.3.4:8080']);
      expect(v.allow, isTrue);
      expect(v.exitCountry, 'SG');
    });
    test('proxy yang tidak mengubah IP diblokir', () async {
      final v = await runIpGuard(
        proxy: '1.2.3.4:8080',
        trace: (p) async => trace('1.1.1.1'),
      );
      expect(v.allow, isFalse);
    });
    test('kunci IP: hanya satu pengukuran lewat proxy', () async {
      final order = <String>[];
      final v = await runIpGuard(
        proxy: '1.2.3.4:8080',
        expectedIp: '9.9.9.9',
        trace: (p) async {
          order.add(p);
          return trace('9.9.9.9');
        },
      );
      expect(order, ['1.2.3.4:8080']);
      expect(v.allow, isTrue);
    });
    test('galat pengukuran: diblokir', () async {
      final v = await runIpGuard(
        proxy: '1.2.3.4:8080',
        trace: (p) async => throw Exception('putus'),
      );
      expect(v.allow, isFalse);
    });
  });

  group('lokasi dan zona waktu', () {
    test('peringatan lokasi vs negara IP', () {
      expect(locationVsExitWarning(-6.2, 106.8, 'ID'), isNull);
      expect(locationVsExitWarning(-6.2, 106.8, 'US'), isNotNull);
      expect(locationVsExitWarning(40.7, -74.0, 'ID'), isNotNull);
      expect(locationVsExitWarning(40.7, -74.0, 'US'), isNull);
      expect(locationVsExitWarning(-6.2, 106.8, null), isNull);
    });
    test('parseOpenMeteoTimezone', () {
      expect(parseOpenMeteoTimezone('{"timezone":"Asia/Jakarta","x":1}'),
          'Asia/Jakarta');
      expect(parseOpenMeteoTimezone('{"timezone":"America/Argentina/Buenos_Aires"}'),
          'America/Argentina/Buenos_Aires');
      expect(parseOpenMeteoTimezone('{"timezone":"x\'; alert(1)//"}'), isNull);
      expect(parseOpenMeteoTimezone('bukan json'), isNull);
    });
    test('cadangan zona waktu Indonesia', () {
      expect(idTimezoneForCoords(-6.2, 106.8), 'Asia/Jakarta');
      expect(idTimezoneForCoords(-8.65, 115.2), 'Asia/Makassar');
      expect(idTimezoneForCoords(-2.5, 140.7), 'Asia/Jayapura');
      expect(idTimezoneForCoords(40.7, -74.0), isNull);
    });
    test('lookupTimezone: API sukses, gagal -> cadangan', () async {
      expect(
        await lookupTimezone(40.7, -74.0,
            fetchText: (u, p) async => '{"timezone":"America/New_York"}'),
        'America/New_York',
      );
      expect(
        await lookupTimezone(-6.2, 106.8,
            fetchText: (u, p) async => throw Exception('offline')),
        'Asia/Jakarta',
      );
      expect(
        await lookupTimezone(40.7, -74.0,
            fetchText: (u, p) async => throw Exception('offline')),
        isNull,
      );
    });
  });
}
