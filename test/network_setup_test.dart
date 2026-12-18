import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/dns_catalog.dart';
import 'package:wrt_flutter/models/network_setup.dart';
import 'package:wrt_flutter/models/proxy_entry.dart';

void main() {
  group('katalog DNS', () {
    test('semua preset berisi alamat IPv4 yang sah', () {
      for (final p in kDnsPresets) {
        expect(dnsAddressError(p.primary, required: true), isNull, reason: p.id);
        expect(dnsAddressError(p.secondary), isNull, reason: p.id);
        expect(p.primary, isNot(p.secondary), reason: p.id);
      }
    });

    test('id preset unik dan bisa dicari', () {
      final ids = kDnsPresets.map((p) => p.id).toSet();
      expect(ids.length, kDnsPresets.length);
      expect(dnsPresetById('cloudflare')?.primary, '1.1.1.1');
      expect(dnsPresetById('tidak-ada'), isNull);
    });

    test('alamat tidak sah ditolak', () {
      expect(dnsAddressError('256.1.1.1'), isNotNull);
      expect(dnsAddressError('1.1.1'), isNotNull);
      expect(dnsAddressError('dns.google'), isNotNull);
      expect(dnsAddressError('2606:4700:4700::1111'), isNotNull);
      expect(dnsAddressError('0.0.0.0'), isNotNull);
      expect(dnsAddressError('127.0.0.1'), isNotNull);
      expect(dnsAddressError('10.77.0.1'), isNotNull);
    });

    test('kolom wajib dan opsional', () {
      expect(dnsAddressError('', required: true), isNotNull);
      expect(dnsAddressError(''), isNull);
      expect(dnsAddressError(' 8.8.8.8 '), isNull);
    });
  });

  group('NetworkSetup', () {
    test('bawaan: tanpa VPN, Cloudflare, tanpa proxy', () {
      const s = NetworkSetup.defaults;
      expect(s.mode, NetworkMode.webview);
      expect(s.proxyId, '');
      expect(s.dnsServers, ['1.1.1.1', '1.0.0.1']);
      expect(s.dnsError, isNull);
    });

    test('mode VPN mewajibkan DNS utama, mode lain tidak', () {
      const empty = NetworkSetup(dnsPresetId: '', dnsPrimary: '', dnsSecondary: '');
      expect(empty.dnsError, isNull);
      expect(empty.copyWith(mode: NetworkMode.vpn).dnsError, isNotNull);
    });

    test('DNS cadangan tanpa utama ditolak', () {
      const s = NetworkSetup(dnsPrimary: '', dnsSecondary: '1.0.0.1');
      expect(s.dnsError, isNotNull);
    });

    test('DNS cadangan salah ditandai', () {
      const s = NetworkSetup(dnsPrimary: '1.1.1.1', dnsSecondary: 'abc');
      expect(s.dnsError, contains('cadangan'));
    });

    test('withPreset mengisi alamat dari preset', () {
      final s = NetworkSetup.defaults.withPreset(dnsPresetById('google')!);
      expect(s.dnsPresetId, 'google');
      expect(s.dnsServers, ['8.8.8.8', '8.8.4.4']);
    });

    test('JSON bolak-balik dan data rusak jatuh ke bawaan', () {
      final s = const NetworkSetup(
        mode: NetworkMode.vpn,
        proxyId: 'p1',
        dnsPresetId: kDnsCustomId,
        dnsPrimary: '9.9.9.9',
        dnsSecondary: '',
      );
      final back = NetworkSetup.fromJsonString(s.toJsonString());
      expect(back.mode, NetworkMode.vpn);
      expect(back.proxyId, 'p1');
      expect(back.dnsPrimary, '9.9.9.9');
      expect(back.dnsServers, ['9.9.9.9']);
      final adBlocked = s.copyWith(adBlockEnabled: true);
      expect(NetworkSetup.fromJsonString(adBlocked.toJsonString()).adBlockEnabled, isTrue);
      expect(NetworkSetup.fromJsonString('bukan json').mode, NetworkMode.webview);
      expect(NetworkSetup.fromJsonString(null).dnsPrimary, '1.1.1.1');
      expect(NetworkSetup.fromJsonString('{"dnsPrimary":"1.1.1.1"}').adBlockEnabled, isFalse);
    });
  });

  group('proxy sistem lewat VPN', () {
    ProxyEntry e(ProxyScheme sch, {bool auth = false}) => ProxyEntry(
          id: 'x',
          scheme: sch,
          host: '203.0.113.5',
          port: 8080,
          hasAuth: auth,
        );

    test('HTTP tanpa login bisa', () {
      expect(vpnProxyProblem(e(ProxyScheme.http)), isNull);
    });

    test('SOCKS5, HTTPS, dan proxy berlogin tidak bisa sebagai proxy sistem', () {
      expect(vpnProxyProblem(e(ProxyScheme.socks5)), isNotNull);
      expect(vpnProxyProblem(e(ProxyScheme.https)), isNotNull);
      expect(vpnProxyProblem(e(ProxyScheme.http, auth: true)), isNotNull);
    });

    test('hanya SOCKS5 aktif memilih mesin tun2socks', () {
      expect(usesTun2SocksFullTunnel(e(ProxyScheme.socks5)), isTrue);
      expect(usesTun2SocksFullTunnel(e(ProxyScheme.socks5, auth: true)), isTrue);
      expect(usesTun2SocksFullTunnel(e(ProxyScheme.http)), isFalse);
      expect(usesTun2SocksFullTunnel(e(ProxyScheme.https)), isFalse);
      expect(
        usesTun2SocksFullTunnel(ProxyEntry(
          id: 'x',
          scheme: ProxyScheme.socks5,
          host: '203.0.113.5',
          port: 8080,
          enabled: false,
        )),
        isFalse,
      );
      expect(usesTun2SocksFullTunnel(null), isFalse);
    });
  });

  group('pemilih proxy sesuai negara lokasi', () {
    ProxyEntry candidate(
      String id, {
      String country = 'ID',
      ProxyScheme scheme = ProxyScheme.http,
      bool enabled = true,
      bool healthy = true,
      String? ip = '8.8.8.8',
      int? traceMs = 100,
      DateTime? checkedAt,
      bool tested = true,
    }) =>
        ProxyEntry(
          id: id,
          host: 'proxy-$id.example',
          port: 8080,
          scheme: scheme,
          enabled: enabled,
          healthy: healthy,
          exitIp: ip,
          exitCountry: country,
          traceMs: traceMs,
          checkedAt: tested ? checkedAt ?? DateTime.now() : null,
        );

    test('memilih exit IP negara yang cocok dengan latensi terbaik', () {
      final selected = bestProxyForCountry(
        [
          candidate('slow', traceMs: 400),
          candidate('wrong', country: 'US', traceMs: 1),
          candidate('fast', country: 'id', traceMs: 50),
        ],
        countryCode: ' ID ',
        mode: NetworkMode.webview,
      );
      expect(selected?.id, 'fast');
    });

    test('mengabaikan proxy mati, belum dites, tanpa IP, atau negara salah', () {
      final selected = bestProxyForCountry(
        [
          candidate('disabled', enabled: false, traceMs: 1),
          candidate('unhealthy', healthy: false, traceMs: 2),
          candidate('untested', tested: false, traceMs: 2),
          candidate('no-ip', ip: null, traceMs: 3),
          candidate(
            'stale',
            checkedAt: DateTime.now().subtract(const Duration(days: 2)),
            traceMs: 3,
          ),
          candidate('wrong-country', country: 'US', traceMs: 4),
        ],
        countryCode: 'ID',
        mode: NetworkMode.webview,
      );
      expect(selected, isNull);
      expect(
        bestProxyForCountry(
          [candidate('x')],
          countryCode: 'xx1',
          mode: NetworkMode.webview,
        ),
        isNull,
      );
    });

    test('mode VPN hanya memilih SOCKS5 yang mendukung full tunnel', () {
      final selected = bestProxyForCountry(
        [
          candidate('http', traceMs: 1),
          candidate('socks', scheme: ProxyScheme.socks5, traceMs: 40),
        ],
        countryCode: 'ID',
        mode: NetworkMode.vpn,
      );
      expect(selected?.id, 'socks');
    });
  });
}
