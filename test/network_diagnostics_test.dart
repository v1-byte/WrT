import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/network_diagnostics.dart';
import 'package:wrt_flutter/services/webview_ip_probe.dart';

LatencyResult _lat(String label, String host,
    {List<int> samples = const [100, 110, 120], String? error, int? dns = 20}) {
  return LatencyResult(
    label: label,
    host: host,
    dnsMs: dns,
    samples: samples,
    attempts: 3,
    error: error,
    statusCode: samples.isEmpty ? null : 200,
  );
}

DiagnosticsReport _report({
  bool online = true,
  List<LatencyResult>? latency,
  IpResult ip = const IpResult(ip: '203.0.113.5', source: 'Cloudflare'),
  IpResult? webViewIp,
  LatencyResult? proxyTcp,
  bool? proxySupported = true,
}) {
  return DiagnosticsReport(
    at: DateTime(2026, 12, 3, 10),
    net: {'online': online, 'label': 'Wi-Fi'},
    latency: latency ??
        [
          _lat('Internet umum', 'www.gstatic.com'),
          _lat('Cloudflare', 'www.cloudflare.com'),
          _lat('OpenRouter (Kopilot)', 'openrouter.ai'),
        ],
    ip: ip,
    webView: WebViewInfo(
        package: 'com.google.android.webview',
        version: '120',
        proxySupported: proxySupported),
    webViewIp: webViewIp,
    proxyTcp: proxyTcp,
  );
}

LatencyResult _tcp({List<int> samples = const [40, 45, 50], String? error}) =>
    LatencyResult(
      label: 'Proxy (TCP)',
      host: '198.51.100.7:8080',
      dnsMs: null,
      samples: samples,
      attempts: 3,
      error: error,
      statusCode: null,
    );

WebViewErrorEntry _err(String description,
    {bool mainFrame = true, String? type, int code = -1}) {
  return WebViewErrorEntry(
    time: DateTime(2026, 12, 3, 10),
    url: 'https://example.com/',
    code: code,
    description: description,
    type: type,
    mainFrame: mainFrame,
  );
}

Finding? _find(List<Finding> fs, String titlePart) {
  for (final f in fs) {
    if (f.title.contains(titlePart)) return f;
  }
  return null;
}

void main() {
  group('analyzeDiagnostics: jaringan dasar', () {
    test('semua sehat -> tidak ada error/warn', () {
      final fs = analyzeDiagnostics(report: _report(), errors: [], proxy: '');
      expect(fs.where((f) => f.severity == Severity.error), isEmpty);
      expect(fs.where((f) => f.severity == Severity.warn), isEmpty);
      expect(_find(fs, 'Latensi baik'), isNotNull);
    });

    test('jaringan belum tervalidasi -> error', () {
      final fs = analyzeDiagnostics(
          report: _report(online: false), errors: [], proxy: '');
      final f = _find(fs, 'belum tervalidasi');
      expect(f, isNotNull);
      expect(f!.severity, Severity.error);
      expect(f.actions, contains(FixAction.openNetworkSettings));
    });

    test('semua target gagal -> error "Tidak ada target yang terjangkau"', () {
      final fs = analyzeDiagnostics(
        report: _report(latency: [
          _lat('A', 'a.test', samples: [], error: 'timeout', dns: null),
          _lat('B', 'b.test', samples: [], error: 'timeout', dns: null),
        ]),
        errors: [],
        proxy: '',
      );
      expect(_find(fs, 'Tidak ada target')!.severity, Severity.error);
    });

    test('satu target gagal -> warn, OpenRouter menyebut Kopilot', () {
      final fs = analyzeDiagnostics(
        report: _report(latency: [
          _lat('Internet umum', 'www.gstatic.com'),
          _lat('OpenRouter (Kopilot)', 'openrouter.ai',
              samples: [], error: 'timeout'),
        ]),
        errors: [],
        proxy: '',
      );
      final f = _find(fs, 'OpenRouter');
      expect(f!.severity, Severity.warn);
      expect(f.detail, contains('Kopilot'));
    });

    test('sebagian percobaan gagal -> "tidak stabil"', () {
      final fs = analyzeDiagnostics(
        report: _report(latency: [
          _lat('Cloudflare', 'www.cloudflare.com', samples: [100], error: 'timeout'),
        ]),
        errors: [],
        proxy: '',
      );
      expect(_find(fs, 'tidak stabil')!.severity, Severity.warn);
    });

    test('ambang latensi: 300 -> info, 800 -> warn', () {
      final mid = analyzeDiagnostics(
        report: _report(latency: [
          _lat('A', 'a.test', samples: [300, 300, 300]),
        ]),
        errors: [],
        proxy: '',
      );
      expect(_find(mid, 'Latensi sedang')!.severity, Severity.info);

      final high = analyzeDiagnostics(
        report: _report(latency: [
          _lat('A', 'a.test', samples: [800, 800, 800]),
        ]),
        errors: [],
        proxy: '',
      );
      expect(_find(high, 'Latensi tinggi')!.severity, Severity.warn);
    });

    test('DNS >= 500 ms -> warn', () {
      final fs = analyzeDiagnostics(
        report: _report(latency: [
          _lat('A', 'slow.test', dns: 500),
        ]),
        errors: [],
        proxy: '',
      );
      expect(_find(fs, 'DNS lambat')!.severity, Severity.warn);
    });

    test('IP publik gagal dicek -> warn', () {
      final fs = analyzeDiagnostics(
        report: _report(ip: const IpResult(error: 'timeout')),
        errors: [],
        proxy: '',
      );
      expect(_find(fs, 'IP publik tidak bisa dicek')!.severity, Severity.warn);
    });

    test('urutan: error dulu, ok terakhir', () {
      final fs = analyzeDiagnostics(
        report: _report(online: false),
        errors: [_err('net::ERR_PROXY_CONNECTION_FAILED')],
        proxy: '1.2.3.4:8080',
      );
      final order = fs.map((f) => f.severity.index).toList();
      expect(order, [...order]..sort());
    });
  });

  group('analyzeDiagnostics: proxy dan kebocoran', () {
    const proxy = '198.51.100.7:8080';

    test('WebView tidak mendukung proxy -> error', () {
      final fs = analyzeDiagnostics(
        report: _report(proxySupported: false),
        errors: [],
        proxy: proxy,
      );
      final f = _find(fs, 'tidak mendukung proxy');
      expect(f!.severity, Severity.error);
      expect(f.actions, contains(FixAction.clearProxy));
    });

    test('proxy aktif tapi IP WebView belum diukur -> info + tombol cek IP', () {
      final fs = analyzeDiagnostics(report: _report(), errors: [], proxy: proxy);
      final f = _find(fs, 'Profil aktif memakai proxy');
      expect(f!.severity, Severity.info);
      expect(f.actions, contains(FixAction.openIpInWebView));
    });

    test('IP WebView sama dengan IP perangkat -> error kebocoran', () {
      final fs = analyzeDiagnostics(
        report: _report(
          webViewIp: const IpResult(ip: '203.0.113.5', source: 'WebView'),
        ),
        errors: [],
        proxy: proxy,
      );
      final f = _find(fs, 'Proxy kemungkinan bocor');
      expect(f, isNotNull);
      expect(f!.severity, Severity.error);
      expect(f.actions, contains(FixAction.clearProxy));
    });

    test('perbandingan IP tidak peka huruf besar/kecil (IPv6)', () {
      final fs = analyzeDiagnostics(
        report: _report(
          ip: const IpResult(ip: '2001:DB8::1', source: 'Cloudflare'),
          webViewIp: const IpResult(ip: '2001:db8::1', source: 'WebView'),
        ),
        errors: [],
        proxy: proxy,
      );
      expect(_find(fs, 'Proxy kemungkinan bocor'), isNotNull);
    });

    test('IP WebView berbeda -> ok, bukan kebocoran', () {
      final fs = analyzeDiagnostics(
        report: _report(
          webViewIp: const IpResult(ip: '198.51.100.99', source: 'WebView'),
        ),
        errors: [],
        proxy: proxy,
      );
      expect(_find(fs, 'Proxy kemungkinan bocor'), isNull);
      expect(_find(fs, 'Proxy terpakai')!.severity, Severity.ok);
    });

    test('IP WebView gagal, koneksi langsung ok -> proxy bermasalah', () {
      final fs = analyzeDiagnostics(
        report: _report(
          webViewIp: const IpResult(source: 'WebView', error: 'timeout'),
        ),
        errors: [],
        proxy: proxy,
      );
      final f = _find(fs, 'WebView gagal lewat proxy');
      expect(f!.severity, Severity.error);
      expect(f.detail, contains('kemungkinan mati'));
    });

    test('IP WebView gagal, koneksi langsung juga gagal -> arahkan ke jaringan', () {
      final fs = analyzeDiagnostics(
        report: _report(
          latency: [_lat('A', 'a.test', samples: [], error: 'timeout', dns: null)],
          webViewIp: const IpResult(source: 'WebView', error: 'timeout'),
        ),
        errors: [],
        proxy: proxy,
      );
      expect(_find(fs, 'WebView gagal lewat proxy')!.detail,
          contains('periksa jaringan'));
    });

    test('IP perangkat gagal tapi WebView ok -> info, bukan kebocoran', () {
      final fs = analyzeDiagnostics(
        report: _report(
          ip: const IpResult(error: 'timeout'),
          webViewIp: const IpResult(ip: '198.51.100.99', source: 'WebView'),
        ),
        errors: [],
        proxy: proxy,
      );
      expect(_find(fs, 'Proxy kemungkinan bocor'), isNull);
      expect(_find(fs, 'IP perangkat tidak'), isNotNull);
    });

    test('tanpa proxy: IP WebView diabaikan', () {
      final fs = analyzeDiagnostics(
        report: _report(
          webViewIp: const IpResult(ip: '203.0.113.5', source: 'WebView'),
        ),
        errors: [],
        proxy: '   ',
      );
      expect(_find(fs, 'Proxy'), isNull);
    });
  });

  group('analyzeDiagnostics: log galat WebView', () {
    test('log kosong -> ok', () {
      final fs = analyzeDiagnostics(report: _report(), errors: [], proxy: '');
      expect(_find(fs, 'Tidak ada galat halaman')!.severity, Severity.ok);
    });

    test('hanya sub-resource -> ok + info jumlah sub-resource', () {
      final fs = analyzeDiagnostics(
        report: _report(),
        errors: [_err('net::ERR_FAILED', mainFrame: false)],
        proxy: '',
      );
      expect(_find(fs, 'Tidak ada galat halaman'), isNotNull);
      expect(_find(fs, '1 galat sub-resource'), isNotNull);
    });

    final cases = <String, (String, Severity)>{
      'net::ERR_PROXY_CONNECTION_FAILED': ('Proxy bermasalah', Severity.error),
      'net::ERR_TUNNEL_CONNECTION_FAILED': ('Proxy bermasalah', Severity.error),
      'net::ERR_INTERNET_DISCONNECTED': ('tidak ada internet', Severity.error),
      'net::ERR_NAME_NOT_RESOLVED': ('DNS gagal', Severity.warn),
      'net::ERR_CONNECTION_TIMED_OUT': ('timeout', Severity.warn),
      'net::ERR_CERT_DATE_INVALID': ('sertifikat', Severity.warn),
      'net::ERR_CONNECTION_REFUSED': ('Koneksi ditolak', Severity.warn),
    };
    cases.forEach((desc, expected) {
      test('klasifikasi $desc', () {
        final fs = analyzeDiagnostics(
          report: _report(),
          errors: [_err(desc)],
          proxy: '',
        );
        final f = _find(fs, expected.$1);
        expect(f, isNotNull, reason: 'temuan "${expected.$1}" tidak ada');
        expect(f!.severity, expected.$2);
      });
    });

    test('galat halaman memunculkan saran bersihkan data', () {
      final fs = analyzeDiagnostics(
        report: _report(),
        errors: [_err('net::ERR_NAME_NOT_RESOLVED')],
        proxy: '',
      );
      final f = _find(fs, 'bersihkan data lama');
      expect(f!.actions,
          containsAll([FixAction.clearWebData, FixAction.clearErrorLog]));
    });

    test('tombol lepas proxy hanya muncul bila profil memakai proxy', () {
      final tanpa = analyzeDiagnostics(
        report: _report(),
        errors: [_err('net::ERR_CONNECTION_TIMED_OUT')],
        proxy: '',
      );
      expect(_find(tanpa, 'timeout')!.actions,
          isNot(contains(FixAction.clearProxy)));

      final dengan = analyzeDiagnostics(
        report: _report(),
        errors: [_err('net::ERR_CONNECTION_TIMED_OUT')],
        proxy: '198.51.100.7:8080',
      );
      expect(_find(dengan, 'timeout')!.actions, contains(FixAction.clearProxy));
    });
  });

  group('fungsi bantu', () {
    test('maskIp IPv4 dan IPv6', () {
      expect(maskIp('203.0.113.5'), '203.0.113.x');
      expect(maskIp('2001:db8:abcd::1'), '2001:db8::x');
      expect(maskIp('bukan-ip'), 'bukan-ip');
    });

    test('sanitizeUrl membuang query, fragment, dan userinfo', () {
      expect(
        WebViewErrorLog.sanitizeUrl('https://user:pw@example.com/a/b?token=1#x'),
        'https://example.com/a/b',
      );
    });

    test('parseCloudflareTrace', () {
      final r = parseCloudflareTrace('fl=1\nip=203.0.113.5\nloc=ID\ncolo=CGK\n');
      expect(r.ok, isTrue);
      expect(r.ip, '203.0.113.5');
      expect(r.country, 'ID');
      expect(r.colo, 'CGK');
      expect(parseCloudflareTrace('<html>blokir</html>').ok, isFalse);
    });

    test('decodeJsResult menangani string berkode JSON dan teks mentah', () {
      expect(decodeJsResult('"ip=1.2.3.4\\nloc=ID"'), 'ip=1.2.3.4\nloc=ID');
      expect(decodeJsResult('ip=1.2.3.4'), 'ip=1.2.3.4');
    });

    test('sameIp', () {
      expect(sameIp(' 1.2.3.4 ', '1.2.3.4'), isTrue);
      expect(sameIp('1.2.3.4', '1.2.3.5'), isFalse);
    });
  });

  group('buildDiagnosticsReport', () {
    test('mode AI: IP disamarkan, proxy hanya ya/tidak, URL galat dibuang', () {
      final report = _report(
        webViewIp: const IpResult(ip: '203.0.113.5', source: 'WebView'),
      );
      final errors = [_err('net::ERR_FAILED')];
      final findings =
          analyzeDiagnostics(report: report, errors: errors, proxy: '198.51.100.7:8080');
      final text = buildDiagnosticsReport(
        report: report,
        errors: errors,
        proxy: '198.51.100.7:8080',
        findings: findings,
        forAi: true,
      );
      expect(text, isNot(contains('203.0.113.5')));
      expect(text, isNot(contains('198.51.100.7')));
      expect(text, isNot(contains('https://example.com')));
      expect(text, contains('203.0.113.x'));
      expect(text, contains('SAMA dengan IP perangkat'));
    });
  });

  group('proxy TCP, jitter, riwayat', () {
    const proxy = '198.51.100.7:8080';

    test('parseProxyHostPort', () {
      expect(parseProxyHostPort('198.51.100.7:8080'),
          (host: '198.51.100.7', port: 8080));
      expect(parseProxyHostPort('http://user:pw@proxy.test:3128/'),
          (host: 'proxy.test', port: 3128));
      expect(parseProxyHostPort('[2001:db8::1]:1080'),
          (host: '2001:db8::1', port: 1080));
      expect(parseProxyHostPort('tanpa-port'), isNull);
      expect(parseProxyHostPort('host:99999'), isNull);
      expect(parseProxyHostPort('  '), isNull);
    });

    test('jitterMs = rata-rata selisih antar sampel', () {
      expect(_lat('A', 'a.test', samples: [100, 200, 100]).jitterMs, 100);
      expect(_lat('A', 'a.test', samples: [100]).jitterMs, isNull);
    });

    test('TCP ke proxy gagal, internet ok -> proxy mati', () {
      final fs = analyzeDiagnostics(
        report: _report(proxyTcp: _tcp(samples: [], error: 'Connection refused')),
        errors: [],
        proxy: proxy,
      );
      final f = _find(fs, 'Proxy tidak terjangkau');
      expect(f!.severity, Severity.error);
      expect(f.detail, contains('proxy-nya sendiri'));
    });

    test('TCP ke proxy gagal, internet juga gagal -> arahkan ke jaringan', () {
      final fs = analyzeDiagnostics(
        report: _report(
          latency: [_lat('A', 'a.test', samples: [], error: 'timeout', dns: null)],
          proxyTcp: _tcp(samples: [], error: 'timeout'),
        ),
        errors: [],
        proxy: proxy,
      );
      expect(_find(fs, 'Proxy tidak terjangkau')!.detail,
          contains('periksa jaringan'));
    });

    test('TCP proxy lambat -> warn', () {
      final fs = analyzeDiagnostics(
        report: _report(proxyTcp: _tcp(samples: [900, 900, 900])),
        errors: [],
        proxy: proxy,
      );
      expect(_find(fs, 'Proxy lambat')!.severity, Severity.warn);
    });

    test('TCP ok tapi WebView gagal -> saran autentikasi/protokol', () {
      final fs = analyzeDiagnostics(
        report: _report(
          proxyTcp: _tcp(),
          webViewIp: const IpResult(source: 'WebView', error: 'timeout'),
        ),
        errors: [],
        proxy: proxy,
      );
      expect(_find(fs, 'WebView gagal lewat proxy')!.detail,
          contains('autentikasi'));
    });

    test('tanpa proxy, hasil TCP diabaikan', () {
      final fs = analyzeDiagnostics(
        report: _report(proxyTcp: _tcp(samples: [], error: 'x')),
        errors: [],
        proxy: '',
      );
      expect(_find(fs, 'Proxy'), isNull);
    });

    test('jitter tinggi -> warn', () {
      final fs = analyzeDiagnostics(
        report: _report(latency: [
          _lat('A', 'a.test', samples: [100, 400, 100]),
        ]),
        errors: [],
        proxy: '',
      );
      expect(_find(fs, 'Jitter tinggi')!.severity, Severity.warn);
    });

    test('tren: memburuk >= 2x rata-rata dan selisih >= 200 ms', () {
      final prev = [
        _report(latency: [_lat('A', 'a.test', samples: [100, 100, 100])]),
        _report(latency: [_lat('A', 'a.test', samples: [120, 120, 120])]),
      ];
      final fs = analyzeDiagnostics(
        report: _report(latency: [_lat('A', 'a.test', samples: [500, 500, 500])]),
        errors: [],
        proxy: '',
        previous: prev,
      );
      expect(_find(fs, 'memburuk')!.severity, Severity.warn);
    });

    test('tren: tanpa riwayat cukup (<2) tidak memicu', () {
      final fs = analyzeDiagnostics(
        report: _report(latency: [_lat('A', 'a.test', samples: [900, 900, 900])]),
        errors: [],
        proxy: '',
        previous: [_report()],
      );
      expect(_find(fs, 'memburuk'), isNull);
    });
  });
}
