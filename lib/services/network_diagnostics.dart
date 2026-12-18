import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'native_bridge.dart';
import 'webview_ip_probe.dart';

// ---------------------------------------------------------------------------
// Log galat WebView
// ---------------------------------------------------------------------------

/// Satu galat WebView. URL sudah dibersihkan dari query/fragment supaya token
/// atau parameter pribadi tidak ikut tercatat.
class WebViewErrorEntry {
  final DateTime time;
  final String url;
  final int code;
  final String description;
  final String? type;
  final bool mainFrame;

  const WebViewErrorEntry({
    required this.time,
    required this.url,
    required this.code,
    required this.description,
    required this.type,
    required this.mainFrame,
  });
}

/// Log galat WebView di memori (maks. [maxEntries], terbaru di atas).
/// Tidak ditulis ke disk dan hilang saat app ditutup.
class WebViewErrorLog extends ChangeNotifier {
  WebViewErrorLog._();
  static final WebViewErrorLog instance = WebViewErrorLog._();

  static const maxEntries = 60;

  final List<WebViewErrorEntry> _entries = [];
  List<WebViewErrorEntry> get entries => List.unmodifiable(_entries);

  void add({
    required String url,
    required int code,
    required String description,
    String? type,
    required bool mainFrame,
  }) {
    _entries.insert(
      0,
      WebViewErrorEntry(
        time: DateTime.now(),
        url: sanitizeUrl(url),
        code: code,
        description: description,
        type: type,
        mainFrame: mainFrame,
      ),
    );
    if (_entries.length > maxEntries) _entries.removeLast();
    notifyListeners();
  }

  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    notifyListeners();
  }

  /// scheme://host/path saja (tanpa query, fragment, atau userinfo).
  static String sanitizeUrl(String raw) {
    final u = Uri.tryParse(raw);
    if (u == null || u.host.isEmpty) {
      return raw.length > 80 ? '${raw.substring(0, 80)}…' : raw;
    }
    final path = u.path.length > 80 ? '${u.path.substring(0, 80)}…' : u.path;
    return '${u.scheme}://${u.host}$path';
  }
}

// ---------------------------------------------------------------------------
// Model hasil
// ---------------------------------------------------------------------------

class LatencyResult {
  final String label;
  final String host;
  final int? dnsMs;
  final List<int> samples; // ms, hanya yang berhasil
  final int attempts;
  final String? error; // galat terakhir
  final int? statusCode;

  const LatencyResult({
    required this.label,
    required this.host,
    required this.dnsMs,
    required this.samples,
    required this.attempts,
    required this.error,
    required this.statusCode,
  });

  bool get reachable => samples.isNotEmpty;
  int get failures => attempts - samples.length;

  int? get medianMs {
    if (samples.isEmpty) return null;
    final s = [...samples]..sort();
    return s[s.length ~/ 2];
  }

  /// Jitter = rata-rata selisih mutlak antar sampel berurutan (ms).
  /// null bila sampel < 2.
  int? get jitterMs {
    if (samples.length < 2) return null;
    var sum = 0;
    for (var i = 1; i < samples.length; i++) {
      sum += (samples[i] - samples[i - 1]).abs();
    }
    return (sum / (samples.length - 1)).round();
  }

  int? get minMs => samples.isEmpty ? null : samples.reduce((a, b) => a < b ? a : b);
  int? get maxMs => samples.isEmpty ? null : samples.reduce((a, b) => a > b ? a : b);
}

class IpResult {
  final String? ip;
  final String? country;
  final String? colo;
  final String? source;
  final String? error;

  const IpResult({this.ip, this.country, this.colo, this.source, this.error});

  bool get ok => ip != null && ip!.isNotEmpty;
}

/// Mengurai teks `/cdn-cgi/trace` Cloudflare (baris `kunci=nilai`).
IpResult parseCloudflareTrace(String body, {String source = 'Cloudflare'}) {
  final map = <String, String>{};
  for (final line in const LineSplitter().convert(body)) {
    final i = line.indexOf('=');
    if (i > 0) map[line.substring(0, i).trim()] = line.substring(i + 1).trim();
  }
  final ip = map['ip'];
  if (ip == null || ip.isEmpty) {
    return const IpResult(error: 'respons tidak dikenali');
  }
  return IpResult(ip: ip, country: map['loc'], colo: map['colo'], source: source);
}

/// Dua alamat IP dianggap sama bila teksnya sama (tanpa spasi, huruf besar-kecil).
bool sameIp(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();

class WebViewInfo {
  final String? package;
  final String? version;

  /// null = tidak diketahui (native tidak menjawab).
  final bool? proxySupported;

  const WebViewInfo({this.package, this.version, this.proxySupported});

  factory WebViewInfo.fromMap(Map<String, dynamic> m) => WebViewInfo(
        package: m['package'] as String?,
        version: m['version'] as String?,
        proxySupported: m['proxySupported'] as bool?,
      );
}

/// Memecah string proxy menjadi host dan port. Menerima `host:port`,
/// `scheme://host:port`, `user:pw@host:port`, dan `[ipv6]:port`.
/// null bila tidak bisa diurai.
({String host, int port})? parseProxyHostPort(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return null;
  final scheme = s.indexOf('://');
  if (scheme >= 0) s = s.substring(scheme + 3);
  final slash = s.indexOf('/');
  if (slash >= 0) s = s.substring(0, slash);
  final at = s.lastIndexOf('@');
  if (at >= 0) s = s.substring(at + 1);
  String host;
  String portText;
  if (s.startsWith('[')) {
    final end = s.indexOf(']');
    if (end < 0 || s.length <= end + 2 || s[end + 1] != ':') return null;
    host = s.substring(1, end);
    portText = s.substring(end + 2);
  } else {
    final c = s.lastIndexOf(':');
    if (c <= 0) return null;
    host = s.substring(0, c);
    portText = s.substring(c + 1);
  }
  final port = int.tryParse(portText);
  if (host.isEmpty || port == null || port < 1 || port > 65535) return null;
  return (host: host, port: port);
}

class DiagnosticsReport {
  final DateTime at;
  final Map<String, dynamic> net;
  final List<LatencyResult> latency;
  final IpResult ip;
  final WebViewInfo webView;

  /// IP publik yang terlihat lewat WebView (memakai proxy profil). null =
  /// tidak diukur (profil tanpa proxy, atau WebView tidak mendukung proxy).
  final IpResult? webViewIp;

  /// Uji sambungan TCP ke host:port proxy (tanpa melewati proxy). null =
  /// tidak diukur (tanpa proxy atau proxy tidak bisa diurai).
  final LatencyResult? proxyTcp;

  const DiagnosticsReport({
    required this.at,
    required this.net,
    required this.latency,
    required this.ip,
    required this.webView,
    this.webViewIp,
    this.proxyTcp,
  });

  /// Median terburuk dari target internet yang terjangkau (null bila tak ada).
  int? get worstMedianMs {
    final m = latency.map((r) => r.medianMs).whereType<int>();
    return m.isEmpty ? null : m.reduce((a, b) => a > b ? a : b);
  }
}

enum Severity { error, warn, info, ok }

enum FixAction {
  openNetworkSettings,
  clearProxy,
  clearWebData,
  openIpInWebView,
  clearErrorLog,
  rerun,
}

class Finding {
  final Severity severity;
  final String title;
  final String detail;
  final List<FixAction> actions;

  const Finding(this.severity, this.title, this.detail,
      [this.actions = const []]);
}

// ---------------------------------------------------------------------------
// Pengukur
// ---------------------------------------------------------------------------

class _Target {
  final String label;
  final Uri uri;
  const _Target(this.label, this.uri);
}

class _Probe {
  final int? ms;
  final int? status;
  final String? error;
  const _Probe({this.ms, this.status, this.error});
}

/// Diagnosa jaringan: status perangkat, latensi (DNS + sambung + respons
/// pertama), dan IP publik. Pengujian ini memakai koneksi langsung dari app
/// (Dart), BUKAN lewat proxy WebView.
class NetworkDiagnostics extends ChangeNotifier {
  /// [traceFetcher] dapat diganti (mis. di tes) agar tidak memerlukan WebView.
  NetworkDiagnostics({
    Future<String> Function(String proxy)? traceFetcher,
    Future<int> Function(String host, int port)? tcpConnector,
  })  : _traceFetcher = traceFetcher ?? fetchTraceViaWebView,
        _tcpConnector = tcpConnector ?? _defaultTcpConnect;

  final Future<String> Function(String proxy) _traceFetcher;
  final Future<int> Function(String host, int port) _tcpConnector;

  static const maxHistory = 10;
  final List<DiagnosticsReport> _history = [];

  /// Hasil diagnosa sebelumnya di sesi ini (terbaru di atas, maks. [maxHistory]),
  /// termasuk laporan saat ini di indeks 0. Hanya di memori.
  List<DiagnosticsReport> get history => List.unmodifiable(_history);

  /// Waktu sambung TCP (ms) ke host:port; melempar bila gagal/timeout.
  static Future<int> _defaultTcpConnect(String host, int port) async {
    final sw = Stopwatch()..start();
    final sock =
        await Socket.connect(host, port, timeout: const Duration(seconds: 5));
    sw.stop();
    sock.destroy();
    return sw.elapsedMilliseconds;
  }

  static const _attempts = 3;
  static const _timeout = Duration(seconds: 8);

  static final _baseTargets = <_Target>[
    _Target('Internet umum', Uri.parse('https://www.gstatic.com/generate_204')),
    _Target('Cloudflare', Uri.parse('https://www.cloudflare.com/cdn-cgi/trace')),
  ];

  bool running = false;
  String stage = '';
  String? runError;
  DiagnosticsReport? report;

  /// [proxy] = proxy profil aktif (host:port). Bila tidak kosong, IP juga
  /// diukur lewat WebView dan dibandingkan dengan IP perangkat.
  Future<void> run({
    String proxy = '',
    String aiHost = 'api.openai.com',
    String aiProviderLabel = 'OpenAI GPT',
  }) async {
    if (running) return;
    running = true;
    runError = null;
    stage = 'Membaca status jaringan…';
    notifyListeners();
    try {
      final net = await NativeBridge.networkStatus();
      final wv = WebViewInfo.fromMap(await NativeBridge.webViewInfo());

      stage = 'Mengukur latensi dan IP…';
      notifyListeners();
      final targets = [
        ..._baseTargets,
        _Target('AI API ($aiProviderLabel)', Uri.https(aiHost, '/')),
      ];
      final latencyF = Future.wait(targets.map(_measure));
      final ipF = _checkIp();
      final probeWv = proxy.trim().isNotEmpty && wv.proxySupported != false;
      final wvIpF = probeWv ? _checkIpViaWebView(proxy) : Future.value(null);
      final tcpF = _measureProxyTcp(proxy);
      final latency = await latencyF;
      final ip = await ipF;
      if (probeWv) {
        stage = 'Mengukur IP lewat WebView…';
        notifyListeners();
      }
      final wvIp = await wvIpF;
      final proxyTcp = await tcpF;

      report = DiagnosticsReport(
        at: DateTime.now(),
        net: net,
        latency: latency,
        ip: ip,
        webView: wv,
        webViewIp: wvIp,
        proxyTcp: proxyTcp,
      );
      _history.insert(0, report!);
      if (_history.length > maxHistory) _history.removeLast();
    } catch (e) {
      runError = 'Diagnosa gagal dijalankan: $e';
    } finally {
      running = false;
      stage = '';
      notifyListeners();
    }
  }

  Future<LatencyResult> _measure(_Target t) async {
    final samples = <int>[];
    String? err;
    int? status;
    int? dns;
    try {
      final sw = Stopwatch()..start();
      await InternetAddress.lookup(t.uri.host).timeout(const Duration(seconds: 6));
      dns = sw.elapsedMilliseconds;
    } catch (e) {
      err = 'DNS gagal: ${describeError(e)}';
    }
    if (dns != null) {
      for (var i = 0; i < _attempts; i++) {
        final p = await _probe(t.uri);
        if (p.ms != null) {
          samples.add(p.ms!);
          status = p.status;
        } else {
          err = p.error;
        }
      }
    }
    return LatencyResult(
      label: t.label,
      host: t.uri.host,
      dnsMs: dns,
      samples: samples,
      attempts: _attempts,
      error: err,
      statusCode: status,
    );
  }

  /// Koneksi baru tiap sampel (DNS di-cache OS, tetapi TCP+TLS+respons pertama
  /// dihitung penuh). Body tidak dibaca: klien ditutup paksa setelah header.
  Future<_Probe> _probe(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..userAgent = 'WRT-Diagnostics';
    final sw = Stopwatch()..start();
    try {
      final req = await client.getUrl(uri).timeout(_timeout);
      final res = await req.close().timeout(_timeout);
      sw.stop();
      return _Probe(ms: sw.elapsedMilliseconds, status: res.statusCode);
    } catch (e) {
      return _Probe(error: describeError(e));
    } finally {
      client.close(force: true);
    }
  }

  Future<IpResult> _checkIp() async {
    String? lastErr;
    try {
      final body =
          await _getText(Uri.parse('https://www.cloudflare.com/cdn-cgi/trace'));
      final r = parseCloudflareTrace(body);
      if (r.ok) return r;
      lastErr = r.error;
    } catch (e) {
      lastErr = describeError(e);
    }
    try {
      final body = await _getText(Uri.parse('https://api.ipify.org?format=json'));
      final j = jsonDecode(body);
      final ip = j is Map ? j['ip'] : null;
      if (ip is String && ip.isNotEmpty) {
        return IpResult(ip: ip, source: 'ipify');
      }
      lastErr = 'respons tidak dikenali';
    } catch (e) {
      lastErr = describeError(e);
    }
    return IpResult(error: lastErr);
  }

  Future<LatencyResult?> _measureProxyTcp(String proxy) async {
    final hp = parseProxyHostPort(proxy);
    if (hp == null) return null;
    final samples = <int>[];
    String? err;
    for (var i = 0; i < _attempts; i++) {
      try {
        samples.add(await _tcpConnector(hp.host, hp.port));
      } catch (e) {
        err = describeError(e);
      }
    }
    return LatencyResult(
      label: 'Proxy (TCP)',
      host: '${hp.host}:${hp.port}',
      dnsMs: null,
      samples: samples,
      attempts: _attempts,
      error: err,
      statusCode: null,
    );
  }

  Future<IpResult?> _checkIpViaWebView(String proxy) async {
    try {
      final body = await _traceFetcher(proxy);
      final r = parseCloudflareTrace(body, source: 'WebView');
      return r.ok ? r : IpResult(source: 'WebView', error: r.error);
    } catch (e) {
      return IpResult(source: 'WebView', error: describeError(e));
    }
  }

  Future<String> _getText(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..userAgent = 'WRT-Diagnostics';
    try {
      final req = await client.getUrl(uri).timeout(_timeout);
      final res = await req.close().timeout(_timeout);
      if (res.statusCode != 200) {
        throw HttpException('HTTP ${res.statusCode}', uri: uri);
      }
      final body = await res.transform(utf8.decoder).join().timeout(_timeout);
      return body.length > 4096 ? body.substring(0, 4096) : body;
    } finally {
      client.close(force: true);
    }
  }

  static String describeError(Object e) {
    if (e is TimeoutException) return 'timeout';
    if (e is TlsException) {
      return 'TLS gagal (cek tanggal/jam perangkat, atau jaringan yang mencegat HTTPS)';
    }
    if (e is SocketException) {
      final m = e.osError?.message ?? e.message;
      return m.isEmpty ? 'koneksi gagal' : m;
    }
    if (e is HttpException) return e.message;
    return e.toString();
  }
}

// ---------------------------------------------------------------------------
// Analisis: hasil ukur + log galat -> temuan + tombol perbaikan
// ---------------------------------------------------------------------------

enum _ErrCat { proxy, offline, dns, timeout, cert, connect, other }

_ErrCat _classify(WebViewErrorEntry e) {
  final d = e.description.toUpperCase();
  final t = (e.type ?? '').toLowerCase();
  if (d.contains('PROXY') || d.contains('TUNNEL') || t.contains('proxy')) {
    return _ErrCat.proxy;
  }
  if (d.contains('INTERNET_DISCONNECTED')) return _ErrCat.offline;
  if (d.contains('NAME_NOT_RESOLVED') || d.contains('DNS') || t == 'hostlookup') {
    return _ErrCat.dns;
  }
  if (d.contains('TIMED_OUT') || t == 'timeout') return _ErrCat.timeout;
  if (d.contains('CERT') || d.contains('SSL') || t.contains('ssl')) {
    return _ErrCat.cert;
  }
  if (d.contains('CONNECTION') || d.contains('NETWORK_CHANGED') || t == 'connect') {
    return _ErrCat.connect;
  }
  return _ErrCat.other;
}

List<Finding> analyzeDiagnostics({
  required DiagnosticsReport report,
  required List<WebViewErrorEntry> errors,
  required String proxy,
  List<DiagnosticsReport> previous = const [],
}) {
  final f = <Finding>[];
  final p = proxy.trim();
  final hasProxy = p.isNotEmpty;

  // 1. Status perangkat
  final online = report.net['online'] == true;
  final label = report.net['label']?.toString() ?? '—';
  if (!online) {
    f.add(Finding(
      Severity.error,
      'Android melaporkan jaringan belum tervalidasi',
      'Status: $label. Penyebab umum: tidak ada sinyal/kuota, Wi‑Fi tanpa '
          'internet, atau portal login Wi‑Fi (captive portal) yang belum dibuka.',
      const [FixAction.openNetworkSettings],
    ));
  }

  // 2. Latensi / keterjangkauan
  final lat = report.latency;
  final reachable = lat.where((r) => r.reachable).toList();
  if (reachable.isEmpty) {
    final why = lat.map((r) => r.error).whereType<String>().toSet().join('; ');
    f.add(Finding(
      Severity.error,
      'Tidak ada target yang terjangkau',
      'Semua uji sambung gagal${why.isEmpty ? '' : ' ($why)'}. '
          'Periksa koneksi, mode pesawat, VPN, atau Private DNS.',
      const [FixAction.openNetworkSettings, FixAction.rerun],
    ));
  } else {
    for (final r in lat) {
      if (!r.reachable) {
        final extra = r.label.startsWith('AI API')
            ? ' Kopilot AI tidak akan bisa menjawab selama host ini tidak terjangkau.'
            : '';
        f.add(Finding(
          Severity.warn,
          '${r.label} tidak terjangkau',
          '${r.host}: ${r.error ?? 'gagal'}. Target lain berhasil, jadi '
              'kemungkinan host ini diblokir (DNS, ISP, firewall, atau VPN).$extra',
          const [FixAction.openNetworkSettings, FixAction.rerun],
        ));
      } else if (r.failures > 0) {
        f.add(Finding(
          Severity.warn,
          '${r.label} tidak stabil',
          '${r.failures} dari ${r.attempts} percobaan gagal (${r.error ?? 'galat'}). '
              'Sinyal lemah atau jaringan tersendat.',
          const [FixAction.rerun],
        ));
      }
    }

    final worst = reachable
        .map((r) => r.medianMs ?? 0)
        .reduce((a, b) => a > b ? a : b);
    if (worst >= 800) {
      f.add(Finding(
        Severity.warn,
        'Latensi tinggi ($worst ms)',
        'Waktu sambung + respons pertama lambat. Coba pindah jaringan, '
            'dekati router, atau uji ulang beberapa saat lagi.',
        const [FixAction.rerun],
      ));
    } else if (worst >= 300) {
      f.add(Finding(
        Severity.info,
        'Latensi sedang ($worst ms)',
        'Masih layak untuk membuka halaman, tetapi terasa pada situs berat.',
      ));
    } else {
      f.add(Finding(
        Severity.ok,
        'Latensi baik ($worst ms)',
        'Waktu sambung terburuk dari target yang diuji.',
      ));
    }

    final slowDns = lat.where((r) => (r.dnsMs ?? 0) >= 500).toList();
    if (slowDns.isNotEmpty) {
      f.add(Finding(
        Severity.warn,
        'DNS lambat',
        'Pencarian nama ${slowDns.map((r) => r.host).join(', ')} memakan '
            '≥ 500 ms. Pertimbangkan mengganti Private DNS di pengaturan jaringan.',
        const [FixAction.openNetworkSettings],
      ));
    }
  }

  // 2b. Jitter dan tren dibanding diagnosa sebelumnya
  final jittery = lat.where((r) => (r.jitterMs ?? 0) >= 150).toList();
  if (jittery.isNotEmpty) {
    f.add(Finding(
      Severity.warn,
      'Jitter tinggi',
      'Waktu respons ${jittery.map((r) => r.label).join(', ')} naik-turun '
          '(rata-rata selisih antar sampel ≥ 150 ms). Jaringan tidak stabil; '
          'video call atau situs real-time akan terasa putus-putus.',
      const [FixAction.rerun],
    ));
  }
  final prevWorst = previous
      .map((r) => r.worstMedianMs)
      .whereType<int>()
      .toList();
  final nowWorst = report.worstMedianMs;
  if (nowWorst != null && prevWorst.length >= 2) {
    final avg = prevWorst.reduce((a, b) => a + b) / prevWorst.length;
    if (nowWorst >= avg * 2 && nowWorst - avg >= 200) {
      f.add(Finding(
        Severity.warn,
        'Latensi memburuk dibanding sebelumnya',
        'Sekarang $nowWorst ms, rata-rata ${prevWorst.length} diagnosa '
            'sebelumnya ${avg.round()} ms. Kemungkinan gangguan sementara.',
        const [FixAction.rerun],
      ));
    }
  }

  // 3. IP publik
  if (!report.ip.ok) {
    f.add(Finding(
      Severity.warn,
      'IP publik tidak bisa dicek',
      'Cloudflare dan ipify tidak menjawab (${report.ip.error ?? 'galat'}).',
      const [FixAction.rerun],
    ));
  }

  // 4. Proxy profil aktif + dukungan WebView
  if (hasProxy) {
    if (report.webView.proxySupported == false) {
      f.add(Finding(
        Severity.error,
        'WebView perangkat tidak mendukung proxy',
        'Profil aktif memakai proxy, tetapi halaman WRT Web tidak akan dimuat '
            'dengan proxy. Perbarui "Android System WebView", atau lepas proxy.',
        const [FixAction.clearProxy],
      ));
    } else {
      final tcp = report.proxyTcp;
      if (tcp != null && !tcp.reachable) {
        f.add(Finding(
          Severity.error,
          'Proxy tidak terjangkau (TCP)',
          'Sambungan ke ${tcp.host} gagal (${tcp.error ?? 'galat'}). '
              '${reachable.isNotEmpty ? 'Internet biasa berjalan, jadi proxy-nya sendiri yang mati, salah host:port, atau diblokir.' : 'Internet biasa juga bermasalah, periksa jaringan dulu.'}',
          const [FixAction.clearProxy, FixAction.rerun],
        ));
      } else if (tcp != null && (tcp.medianMs ?? 0) >= 800) {
        f.add(Finding(
          Severity.warn,
          'Proxy lambat (${tcp.medianMs} ms)',
          'Sambungan TCP ke proxy memakan waktu lama; halaman lewat proxy '
              'akan terasa lambat.',
          const [FixAction.rerun],
        ));
      }
      final wvIp = report.webViewIp;
      if (wvIp == null) {
        f.add(Finding(
          Severity.info,
          'Profil aktif memakai proxy',
          'IP di atas adalah IP perangkat (koneksi langsung dari app). '
              'WebView memakai proxy $p, jadi IP yang dilihat situs bisa berbeda. '
              'Buka cek IP di WebView untuk melihat IP yang sebenarnya.',
          const [FixAction.openIpInWebView, FixAction.clearProxy],
        ));
      } else if (!wvIp.ok) {
        final directOk = reachable.isNotEmpty;
        f.add(Finding(
          Severity.error,
          'WebView gagal lewat proxy',
          'Cek IP lewat WebView gagal (${wvIp.error ?? 'galat'})'
              '${report.proxyTcp != null && report.proxyTcp!.reachable ? '. Proxy menerima sambungan TCP, jadi masalahnya kemungkinan autentikasi, protokol (mis. SOCKS vs HTTP), atau proxy menolak situs ini.' : directOk ? ', padahal koneksi langsung dari app berhasil. Proxy $p kemungkinan mati, salah host:port, atau butuh autentikasi.' : '. Koneksi langsung dari app juga bermasalah, jadi periksa jaringan dulu.'}',
          const [FixAction.clearProxy, FixAction.rerun],
        ));
      } else if (!report.ip.ok) {
        f.add(Finding(
          Severity.info,
          'IP lewat WebView terbaca, IP perangkat tidak',
          'Perbandingan proxy tidak bisa dilakukan karena IP perangkat gagal '
              'dicek. Ulangi diagnosa.',
          const [FixAction.rerun],
        ));
      } else if (sameIp(report.ip.ip!, wvIp.ip!)) {
        f.add(Finding(
          Severity.error,
          'Proxy kemungkinan bocor: IP WebView sama dengan IP perangkat',
          'Proxy $p aktif di profil, tetapi situs melihat IP yang sama dengan '
              'IP asli perangkat. Proxy mungkin tidak terpakai oleh WebView, '
              'atau proxy keluar lewat IP yang sama dengan jaringan Anda '
              '(mis. proxy lokal atau VPN pada jaringan yang sama).',
          const [
            FixAction.openIpInWebView,
            FixAction.clearProxy,
            FixAction.rerun,
          ],
        ));
      } else {
        f.add(Finding(
          Severity.ok,
          'Proxy terpakai: IP WebView berbeda dari IP perangkat',
          'Situs melihat IP yang berbeda dari IP asli perangkat. Pada jaringan '
              'IPv4+IPv6, perbedaan versi IP saja belum membuktikan tidak ada '
              'kebocoran; cek juga DNS dan WebRTC di tab Audit.',
        ));
      }
    }
  }

  // 5. Log galat WebView
  final main = errors.where((e) => e.mainFrame).toList();
  final subCount = errors.length - main.length;
  if (main.isEmpty) {
    f.add(Finding(
      Severity.ok,
      'Tidak ada galat halaman di WebView',
      errors.isEmpty
          ? 'Log kosong sejak app dibuka.'
          : 'Hanya galat sub-resource yang tercatat (lihat bawah).',
    ));
  } else {
    final byCat = <_ErrCat, int>{};
    for (final e in main) {
      byCat[_classify(e)] = (byCat[_classify(e)] ?? 0) + 1;
    }
    final proxyFix = hasProxy ? const [FixAction.clearProxy] : <FixAction>[];

    byCat.forEach((cat, n) {
      switch (cat) {
        case _ErrCat.proxy:
          f.add(Finding(
            Severity.error,
            'Proxy bermasalah (${n}x)',
            'WebView gagal lewat proxy profil. Periksa host:port, atau lepas '
                'proxy lalu muat ulang halaman.',
            [...proxyFix, FixAction.openIpInWebView],
          ));
        case _ErrCat.offline:
          f.add(Finding(
            Severity.error,
            'WebView melaporkan tidak ada internet (${n}x)',
            'Aktifkan data/Wi‑Fi lalu muat ulang.',
            const [FixAction.openNetworkSettings],
          ));
        case _ErrCat.dns:
          f.add(Finding(
            Severity.warn,
            'Nama situs tidak ditemukan / DNS gagal (${n}x)',
            'Periksa ejaan URL. Jika URL benar, DNS atau Private DNS jaringan '
                'ini bermasalah.',
            const [FixAction.openNetworkSettings],
          ));
        case _ErrCat.timeout:
          f.add(Finding(
            Severity.warn,
            'Situs tidak merespons / timeout (${n}x)',
            'Jaringan lambat, situs sedang gangguan, atau proxy tidak menjawab.',
            [FixAction.openNetworkSettings, ...proxyFix],
          ));
        case _ErrCat.cert:
          f.add(Finding(
            Severity.warn,
            'Masalah sertifikat / TLS (${n}x)',
            'Periksa tanggal & jam perangkat. Jaringan yang mencegat HTTPS '
                '(portal Wi‑Fi, antivirus, VPN) juga bisa menyebabkannya.',
          ));
        case _ErrCat.connect:
          f.add(Finding(
            Severity.warn,
            'Koneksi ditolak / terputus (${n}x)',
            'Server menolak atau jaringan berganti saat memuat.',
            [FixAction.openNetworkSettings, ...proxyFix],
          ));
        case _ErrCat.other:
          f.add(Finding(
            Severity.info,
            'Galat lain (${n}x)',
            'Lihat detailnya di log galat WebView di bawah.',
          ));
      }
    });

    f.add(const Finding(
      Severity.info,
      'Setelah memperbaiki, bersihkan data lama',
      'Cookie/cache lama bisa ikut memengaruhi hasil setelah proxy atau '
          'jaringan diganti.',
      [FixAction.clearWebData, FixAction.clearErrorLog],
    ));
  }
  if (subCount > 0) {
    f.add(Finding(
      Severity.info,
      '$subCount galat sub-resource',
      'Biasanya gambar/iklan/pelacak yang gagal atau terblokir; aman diabaikan '
          'kecuali halaman terlihat rusak.',
    ));
  }

  // Urutkan: error → warn → info → ok (stabil terhadap urutan penambahan).
  return [
    for (final s in Severity.values) ...f.where((x) => x.severity == s),
  ];
}

// ---------------------------------------------------------------------------
// Laporan teks
// ---------------------------------------------------------------------------

String maskIp(String ip) {
  if (ip.contains(':')) {
    final parts = ip.split(':');
    return '${parts.take(2).join(':')}::x';
  }
  final parts = ip.split('.');
  if (parts.length == 4) return '${parts[0]}.${parts[1]}.${parts[2]}.x';
  return ip;
}

String _two(int n) => n.toString().padLeft(2, '0');
String _hms(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';

/// [forAi] = true: IP disamarkan, proxy hanya "ya/tidak", dan URL galat
/// dibuang (hanya jenis galat). Dipakai untuk "Tanya Kopilot".
String buildDiagnosticsReport({
  required DiagnosticsReport report,
  required List<WebViewErrorEntry> errors,
  required String proxy,
  required List<Finding> findings,
  bool forAi = false,
}) {
  final b = StringBuffer();
  final n = report.net;
  b.writeln('Diagnosa jaringan WRT — ${_hms(report.at)}');
  b.writeln('Jaringan: ${n['label'] ?? '—'} · '
      '${n['online'] == true ? 'tervalidasi' : 'TIDAK tervalidasi'}');
  final down = n['downKbps'];
  if (down is int && down > 0) {
    b.writeln('Perkiraan bandwidth turun: ~${(down / 1000).toStringAsFixed(0)} Mbps');
  }
  final wv = report.webView;
  b.writeln('WebView: ${wv.package ?? '?'} ${wv.version ?? ''} · '
      'proxy didukung: ${wv.proxySupported ?? '?'}');
  final hasProxy = proxy.trim().isNotEmpty;
  b.writeln('Proxy profil aktif: ${hasProxy ? (forAi ? 'ya' : proxy.trim()) : 'tidak'}');

  b.writeln('');
  b.writeln('Latensi (median dari ${report.latency.isEmpty ? 0 : report.latency.first.attempts} percobaan):');
  for (final r in report.latency) {
    if (r.reachable) {
      b.writeln('- ${r.label}: ${r.medianMs} ms '
          '(${r.minMs}–${r.maxMs}), jitter ${r.jitterMs ?? '-'} ms, DNS ${r.dnsMs} ms, '
          '${r.samples.length}/${r.attempts} berhasil');
    } else {
      b.writeln('- ${r.label}: GAGAL (${r.error ?? 'tidak diketahui'})');
    }
  }

  b.writeln('');
  if (report.ip.ok) {
    final ip = forAi ? maskIp(report.ip.ip!) : report.ip.ip!;
    b.writeln('IP publik perangkat: $ip'
        '${report.ip.country != null ? ' (${report.ip.country})' : ''}'
        ' via ${report.ip.source}');
  } else {
    b.writeln('IP publik: gagal dicek (${report.ip.error ?? 'galat'})');
  }

  final t = report.proxyTcp;
  if (t != null) {
    final hostShown = forAi ? 'proxy' : t.host;
    b.writeln(t.reachable
        ? 'TCP ke $hostShown: ${t.medianMs} ms (${t.samples.length}/${t.attempts} berhasil)'
        : 'TCP ke $hostShown: GAGAL (${t.error ?? 'tidak diketahui'})');
  }
  final w = report.webViewIp;
  if (w != null) {
    if (w.ok) {
      final ip = forAi ? maskIp(w.ip!) : w.ip!;
      final same = report.ip.ok && sameIp(report.ip.ip!, w.ip!);
      b.writeln('IP lewat WebView (proxy): $ip'
          '${w.country != null ? ' (${w.country})' : ''}'
          '${report.ip.ok ? (same ? ' — SAMA dengan IP perangkat' : ' — berbeda dari IP perangkat') : ''}');
    } else {
      b.writeln('IP lewat WebView (proxy): gagal (${w.error ?? 'galat'})');
    }
  }

  b.writeln('');
  final main = errors.where((e) => e.mainFrame).length;
  b.writeln('Galat WebView: $main halaman, ${errors.length - main} sub-resource');
  for (final e in errors.take(forAi ? 8 : 15)) {
    b.writeln('- ${_hms(e.time)} ${e.mainFrame ? 'HALAMAN' : 'sub'} '
        '${e.description} (${e.code}${e.type != null ? ', ${e.type}' : ''})'
        '${forAi ? '' : ' ${e.url}'}');
  }

  b.writeln('');
  b.writeln('Temuan:');
  for (final x in findings) {
    b.writeln('- [${x.severity.name}] ${x.title}');
  }
  return b.toString().trimRight();
}
