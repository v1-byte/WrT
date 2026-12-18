import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/proxy_entry.dart';
import 'package:wrt_flutter/services/backup_format.dart';

void main() {
  test('kata sandi dibuang dari string proxy profil', () {
    expect(stripProxyUserinfo('http://user:rahasia@10.0.0.1:8080'), 'http://10.0.0.1:8080');
    expect(stripProxyUserinfo('user:rahasia@10.0.0.1:8080'), '10.0.0.1:8080');
    expect(stripProxyUserinfo('socks5://u:p@a@host:1080'), 'socks5://host:1080');
    expect(stripProxyUserinfo('10.0.0.1:8080'), '10.0.0.1:8080');
    expect(stripProxyUserinfo('  host:3128 '), 'host:3128');
  });

  test('ekspor proxy hanya memuat konfigurasi, tanpa hasil tes dan IP keluar', () {
    final p = ProxyEntry(
      id: 'p1',
      name: 'Jakarta',
      scheme: ProxyScheme.socks5,
      host: 'h.example',
      port: 1080,
      hasAuth: true,
      exitIp: '203.0.113.7',
      lastError: 'timeout',
      tcpMs: 42,
    );
    final m = proxyToBackup(p);
    expect(m.keys.toSet(), {'id', 'name', 'scheme', 'host', 'port', 'enabled', 'hasAuth'});
    expect(m['hasAuth'], isTrue);
    expect(m.toString(), isNot(contains('203.0.113.7')));
  });

  test('impor proxy: port tidak valid ditolak, skema tidak dikenal jadi http', () {
    expect(proxyFromBackup({'host': 'h', 'port': 0}, () => 'x'), isNull);
    expect(proxyFromBackup({'host': '', 'port': 80}, () => 'x'), isNull);
    final e = proxyFromBackup({'host': 'h', 'port': '8080', 'scheme': 'ftp'}, () => 'new-id')!;
    expect(e.scheme, ProxyScheme.http);
    expect(e.port, 8080);
    expect(e.id, 'new-id');
  });

  test('ringkasan impor menyebut proxy yang perlu kata sandi ulang', () {
    const r = BackupImportResult(
      profiles: 2,
      scenarios: 1,
      proxies: 3,
      proxiesNeedPassword: 2,
      scenariosMissingProxy: 1,
    );
    expect(r.summary, contains('2 profil, 1 skenario, 3 proxy'));
    expect(r.summary, contains('2 proxy perlu kata sandi lagi'));
    expect(r.summary, contains('1 skenario memakai proxy yang tidak ada'));
  });

  test('hasil impor melaporkan kredensial yang dihapus saat tujuan berubah', () {
    const r = BackupImportResult(
      profiles: 0,
      scenarios: 0,
      proxies: 1,
      proxiesNeedPassword: 1,
      scenariosMissingProxy: 0,
      proxiesCredentialsReset: 1,
    );
    expect(r.summary, contains('1 proxy berubah tujuan'));
    expect(r.summary, contains('kredensial lamanya dihapus demi keamanan'));
  });

  group('pratinjau pemulihan', () {
    const raw = '{"profiles":[{"id":"a"},{"id":"zzz"},{"nama":"tanpa id"},"bukan map"],'
        '"scenarios":[{"id":"s1"},{"id":"s2"},{"id":""}],'
        '"proxies":['
        '{"id":"p1","host":"sama.example","port":8080,"scheme":"http"},'
        '{"id":"p2","host":"baru.example","port":1080,"scheme":"socks5"},'
        '{"id":"p3","host":"h","port":0},'
        '{"id":"p4","host":"x.example","port":3128}]}';
    final local = [
      const ProxyEntry(id: 'p1', host: 'sama.example', port: 8080, hasAuth: true),
      const ProxyEntry(id: 'p2', host: 'lama.example', port: 1080, scheme: ProxyScheme.socks5, hasAuth: true),
    ];

    test('menghitung baru, menimpa, dilewati, dan kredensial yang dihapus', () {
      final pv = analyzeBackup(raw,
          profileIds: {'a', 'default'}, scenarioIds: {'s1'}, proxies: local);
      expect(pv.profilesOverwrite, 1);
      expect(pv.profilesNew, 2); // id baru + tanpa id
      expect(pv.scenariosOverwrite, 1);
      expect(pv.scenariosNew, 1); // id kosong dilewati
      expect(pv.proxiesOverwrite, 2);
      expect(pv.proxiesNew, 1);
      expect(pv.proxiesSkipped, 1);
      expect(pv.proxiesCredentialsReset, 1); // hanya p2 yang host-nya berganti
      expect(pv.message, contains('DIHAPUS'));
      expect(pv.message, contains('host, port, atau skema'));
    });

    test('tanpa perubahan tujuan tidak ada peringatan kata sandi', () {
      final pv = analyzeBackup(
          '{"profiles":[],"proxies":[{"id":"p1","host":"sama.example","port":8080}]}',
          profileIds: {}, scenarioIds: {}, proxies: local);
      expect(pv.proxiesCredentialsReset, 0);
      expect(pv.message, isNot(contains('DIHAPUS')));
    });

    test('teks bukan cadangan ditolak seperti impor', () {
      expect(() => analyzeBackup('[]', profileIds: {}, scenarioIds: {}, proxies: []),
          throwsFormatException);
      expect(() => analyzeBackup('{"x":1}', profileIds: {}, scenarioIds: {}, proxies: []),
          throwsFormatException);
    });

    test('proxyDestinationChanged: host, port, atau skema', () {
      const a = ProxyEntry(id: 'p', host: 'h', port: 1);
      expect(proxyDestinationChanged(a, const ProxyEntry(id: 'p', host: 'h', port: 1, name: 'ganti nama')), isFalse);
      expect(proxyDestinationChanged(a, const ProxyEntry(id: 'p', host: 'h2', port: 1)), isTrue);
      expect(proxyDestinationChanged(a, const ProxyEntry(id: 'p', host: 'h', port: 2)), isTrue);
      expect(proxyDestinationChanged(a, const ProxyEntry(id: 'p', host: 'h', port: 1, scheme: ProxyScheme.socks5)), isTrue);
    });
  });
}
