import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/proxy_entry.dart';
import 'package:wrt_flutter/services/ip_options.dart';
import 'package:wrt_flutter/services/proxy_catalog.dart';

void main() {
  group('pushIpHistory', () {
    test('terbaru di depan, tanpa duplikat, maks. 6', () {
      var h = <String>[];
      for (final ip in ['1.1.1.1', '2.2.2.2', '1.1.1.1']) {
        h = pushIpHistory(h, ip);
      }
      expect(h, ['1.1.1.1', '2.2.2.2']);
      for (var i = 10; i < 20; i++) {
        h = pushIpHistory(h, '10.0.0.$i');
      }
      expect(h.length, 6);
      expect(h.first, '10.0.0.19');
    });
    test('IP tidak valid diabaikan', () {
      expect(pushIpHistory(['1.1.1.1'], 'bukan-ip'), ['1.1.1.1']);
    });
  });

  group('decodeIpHistory', () {
    test('toleran terhadap data rusak', () {
      expect(decodeIpHistory(null), isEmpty);
      expect(decodeIpHistory('{rusak'), isEmpty);
      expect(decodeIpHistory('["1.1.1.1", 5, "x", "1.1.1.1"]'), ['1.1.1.1']);
    });
  });

  test('proxyIpOptions: IP keluar teruji didahulukan dari host', () {
    final tested = ProxyEntry.fromJson({
      'id': 'a',
      'name': 'SG',
      'scheme': 'socks5',
      'host': '198.51.100.1',
      'port': 1080,
      'exitIp': '203.0.113.9',
      'exitCountry': 'sg',
      'healthy': true,
    });
    final untested = ProxyEntry.fromJson({
      'id': 'b',
      'name': 'ID',
      'scheme': 'http',
      'host': '198.51.100.2',
      'port': 8080,
    });
    final opts = proxyIpOptions([
      CatalogItem(tested, null),
      CatalogItem(untested, null),
    ]);
    expect(opts.map((o) => o.ip), ['203.0.113.9', '198.51.100.2']);
    expect(opts.first.verified, isTrue);
    expect(opts.first.proxyId, 'a');
    expect(opts.last.verified, isFalse);
  });
}
