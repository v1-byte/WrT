import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'native_bridge.dart';
import 'proxy_auth.dart';
import 'proxy_resolver.dart';
import 'webview_ip_probe.dart';

/// Rute untuk koneksi "kecil" milik aplikasi sendiri (Nominatim, tile peta)
/// yang sebelumnya selalu langsung dan membocorkan IP asli.
enum RouteMode { proxy, direct }

RouteMode routeModeFrom(String? s) =>
    s == 'direct' ? RouteMode.direct : RouteMode.proxy;

enum RouteKind { direct, proxy, blocked }

class RouteTarget {
  final RouteKind kind;
  final ResolvedProxy? proxy;
  final String? reason;

  const RouteTarget._(this.kind, this.proxy, this.reason);
  const RouteTarget.direct() : this._(RouteKind.direct, null, null);
  const RouteTarget.viaProxy(ResolvedProxy p) : this._(RouteKind.proxy, p, null);
  const RouteTarget.blocked(String why) : this._(RouteKind.blocked, null, why);

  bool get isBlocked => kind == RouteKind.blocked;
}

/// Galat saat rute diblokir (gagal tertutup): tidak ada koneksi yang dibuat.
class RouteBlockedException implements Exception {
  final String message;
  const RouteBlockedException(this.message);
  @override
  String toString() => message;
}

/// `HttpClient` bawaan Dart hanya bisa proxy HTTP polos (`host:port`).
/// SOCKS5 dan proxy `https://` hanya bisa lewat WebView.
bool dartCanProxy(ResolvedProxy p) => !p.rule.contains('://');

/// Murni: memilih rute. Tidak pernah diam-diam jatuh ke koneksi langsung bila
/// profil menuntut proxy.
RouteTarget planRoute({required RouteMode mode, required ProxyPlan plan}) {
  if (mode == RouteMode.direct) return const RouteTarget.direct();
  if (plan.candidates.isNotEmpty) return RouteTarget.viaProxy(plan.candidates.first);
  if (plan.required) {
    return const RouteTarget.blocked(
      'Profil meminta proxy, tetapi tidak ada proxy aktif yang bisa dipakai. '
      'Koneksi dibatalkan agar IP asli tidak bocor.',
    );
  }
  return const RouteTarget.direct();
}

typedef RouteResolver = Future<RouteTarget> Function();

typedef TextFetcher = Future<String> Function(
  Uri uri, {
  Map<String, String> headers,
  Duration timeout,
});

/// HttpClient yang mengikuti [t]. Kredensial hanya dijawab untuk host proxy
/// itu sendiri.
HttpClient buildDartHttpClient(
  RouteTarget t, {
  Duration connectTimeout = const Duration(seconds: 10),
}) {
  final c = HttpClient()..connectionTimeout = connectTimeout;
  if (t.kind == RouteKind.proxy && t.proxy != null) {
    final p = t.proxy!;
    final host = p.host.contains(':') ? '[${p.host}]' : p.host;
    c.findProxy = (_) => 'PROXY $host:${p.port}';
    final cr = p.credentials;
    if (cr != null && !cr.isEmpty) {
      c.authenticateProxy = (h, port, scheme, realm) async {
        if (h.toLowerCase() != p.host.toLowerCase()) return false;
        c.addProxyCredentials(
          h,
          port,
          realm ?? '',
          HttpClientBasicCredentials(cr.username, cr.password),
        );
        return true;
      };
    }
  } else {
    c.findProxy = (_) => 'DIRECT';
  }
  return c;
}

/// Pengambil teks (JSON) yang mengikuti rute: langsung, lewat proxy HTTP
/// (HttpClient), atau lewat WebView untuk SOCKS5 / proxy https.
TextFetcher routedTextFetcher(RouteResolver resolve) {
  return (
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final t = await resolve();
    if (t.isBlocked) throw RouteBlockedException(t.reason ?? 'Rute diblokir');
    if (t.kind == RouteKind.proxy && !dartCanProxy(t.proxy!)) {
      return _fetchViaWebView(uri, t.proxy!, timeout);
    }
    final c = buildDartHttpClient(t, connectTimeout: timeout);
    try {
      final req = await c.getUrl(uri);
      headers.forEach((k, v) => req.headers.set(k, v));
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) {
        throw HttpException('Server membalas ${res.statusCode}', uri: uri);
      }
      return await res.transform(utf8.decoder).join();
    } finally {
      c.close(force: true);
    }
  };
}

Future<String> _fetchViaWebView(Uri uri, ResolvedProxy p, Duration timeout) async {
  ProxyAuth.use(p);
  try {
    return await fetchTextViaWebView(uri.toString(), p.rule, timeout: timeout);
  } on WebViewProbeException catch (e) {
    throw HttpException(e.message, uri: uri);
  } finally {
    ProxyAuth.clear();
    await NativeBridge.clearWebProxy();
  }
}

/// Klien http untuk tile peta yang mengikuti rute. Proxy yang tidak bisa
/// dipakai HttpClient (SOCKS5 / https) membuat permintaan ditolak, sehingga
/// peta hanya memakai cache offline, bukan koneksi langsung.
class RoutedHttpClient extends http.BaseClient {
  final RouteResolver resolve;
  final Map<String, http.Client> _clients = {};

  RoutedHttpClient(this.resolve);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final t = await resolve();
    if (t.isBlocked) throw http.ClientException(t.reason ?? 'Rute diblokir', request.url);
    if (t.kind == RouteKind.proxy && !dartCanProxy(t.proxy!)) {
      throw http.ClientException(
        'Proxy ${t.proxy!.rule.split('://').first} tidak bisa dipakai untuk '
        'tile peta; hanya cache offline yang dipakai.',
        request.url,
      );
    }
    final key = t.kind == RouteKind.direct
        ? 'direct'
        : '${t.proxy!.rule}|${t.proxy!.credentials?.username ?? ''}';
    final inner = _clients.putIfAbsent(key, () => IOClient(buildDartHttpClient(t)));
    return inner.send(request);
  }

  @override
  void close() {
    for (final c in _clients.values) {
      c.close();
    }
    _clients.clear();
  }
}
