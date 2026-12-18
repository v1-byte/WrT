import 'dart:async';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;
import 'network_diagnostics.dart' show parseProxyHostPort;

/// Hasil unduhan satu aset.
class AssetResult {
  final String url;
  final int? status;
  final List<int>? bytes;
  final String? contentType;
  final String? error;

  const AssetResult(this.url,
      {this.status, this.bytes, this.contentType, this.error});

  bool get ok =>
      bytes != null && status != null && status! >= 200 && status! < 300;
}

typedef AssetFetcher = Future<AssetResult> Function(Uri uri);

/// Cara aset diunduh. Unduhan berjalan dari app (Dart), BUKAN dari WebView,
/// jadi proxy profil harus diterapkan sendiri. Tipe proxy yang tidak bisa
/// diterapkan membuat unduhan dilewati (gagal tertutup), bukan jalan langsung,
/// supaya IP asli tidak bocor.
class AssetProxy {
  final String? host;
  final int? port;
  final String? unsupportedReason;

  const AssetProxy._(this.host, this.port, this.unsupportedReason);
  const AssetProxy.none() : this._(null, null, null);

  bool get usable => unsupportedReason == null;
  bool get viaProxy => host != null;

  factory AssetProxy.fromProfile(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return const AssetProxy.none();
    final lower = s.toLowerCase();
    if (lower.contains('socks')) {
      return const AssetProxy._(null, null, 'proxy SOCKS');
    }
    final scheme =
        lower.contains('://') ? lower.substring(0, lower.indexOf('://')) : 'http';
    if (scheme != 'http') return AssetProxy._(null, null, 'proxy $scheme');
    if (s.contains('@')) {
      return const AssetProxy._(null, null, 'proxy dengan kata sandi');
    }
    final hp = parseProxyHostPort(s);
    if (hp == null) {
      return const AssetProxy._(null, null, 'format proxy tidak dikenali');
    }
    return AssetProxy._(hp.host, hp.port, null);
  }
}

/// Alamat privat/loopback/link-local: tidak boleh diunduh supaya halaman
/// jahat tidak bisa menyuruh app membaca jaringan lokal pengguna.
bool isPrivateAddress(InternetAddress a) {
  if (a.isLoopback || a.isLinkLocal || a.isMulticast) return true;
  final b = a.rawAddress;
  if (b.length == 4) {
    if (b[0] == 0 || b[0] == 10) return true;
    if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return true;
    if (b[0] == 192 && b[1] == 168) return true;
    if (b[0] == 100 && b[1] >= 64 && b[1] <= 127) return true;
    if (b[0] == 169 && b[1] == 254) return true;
  } else if (b.length == 16) {
    if ((b[0] & 0xfe) == 0xfc) return true;
    if (b.every((x) => x == 0)) return true;
  }
  return false;
}

bool isBlockedHost(String host) {
  final h = host.toLowerCase();
  if (h.isEmpty ||
      h == 'localhost' ||
      h.endsWith('.localhost') ||
      h.endsWith('.local') ||
      h.endsWith('.internal')) {
    return true;
  }
  final a = InternetAddress.tryParse(h);
  return a != null && isPrivateAddress(a);
}

/// Pengunduh HTTP(S): tanpa cookie, dengan User-Agent dan Referer halaman,
/// redirect diikuti manual (maks. 4) dengan pemeriksaan host di tiap lompatan.
AssetFetcher httpAssetFetcher({
  AssetProxy proxy = const AssetProxy.none(),
  String? userAgent,
  String? referer,
  int maxBytes = 5 * 1024 * 1024,
  Duration timeout = const Duration(seconds: 15),
  Future<List<InternetAddress>> Function(String host)? lookup,
}) {
  final resolve = lookup ?? InternetAddress.lookup;

  return (Uri uri) async {
    var cur = uri;
    for (var hop = 0; hop <= 4; hop++) {
      if (cur.scheme != 'http' && cur.scheme != 'https') {
        return AssetResult(uri.toString(), error: 'skema ${cur.scheme} tidak didukung');
      }
      if (isBlockedHost(cur.host)) {
        return AssetResult(uri.toString(), error: 'host lokal diblokir');
      }
      if (!proxy.viaProxy) {
        try {
          final addrs = await resolve(cur.host).timeout(timeout);
          if (addrs.any(isPrivateAddress)) {
            return AssetResult(uri.toString(), error: 'host lokal diblokir');
          }
        } catch (e) {
          return AssetResult(uri.toString(), error: 'DNS gagal');
        }
      }

      final client = HttpClient()..connectionTimeout = timeout;
      if (userAgent != null && userAgent.isNotEmpty) client.userAgent = userAgent;
      if (proxy.viaProxy) {
        client.findProxy = (_) => 'PROXY ${proxy.host}:${proxy.port}';
      }
      try {
        final req = await client.getUrl(cur).timeout(timeout);
        req.followRedirects = false;
        req.headers.set(HttpHeaders.acceptHeader, '*/*');
        if (referer != null && referer.isNotEmpty) {
          req.headers.set(HttpHeaders.refererHeader, referer);
        }
        final res = await req.close().timeout(timeout);

        if (const {301, 302, 303, 307, 308}.contains(res.statusCode)) {
          final loc = res.headers.value(HttpHeaders.locationHeader);
          await res.drain<void>();
          if (loc == null) {
            return AssetResult(uri.toString(),
                status: res.statusCode, error: 'redirect tanpa tujuan');
          }
          cur = cur.resolve(loc);
          continue;
        }

        final len = res.contentLength;
        if (len > maxBytes) {
          await res.drain<void>();
          return AssetResult(uri.toString(),
              status: res.statusCode, error: 'lebih dari ${maxBytes ~/ 1048576} MB');
        }
        final buf = BytesBuilder(copy: false);
        await for (final chunk in res.timeout(timeout)) {
          buf.add(chunk);
          if (buf.length > maxBytes) {
            return AssetResult(uri.toString(),
                status: res.statusCode, error: 'lebih dari ${maxBytes ~/ 1048576} MB');
          }
        }
        return AssetResult(
          uri.toString(),
          status: res.statusCode,
          bytes: buf.takeBytes(),
          contentType: res.headers.contentType?.mimeType,
          error: res.statusCode >= 200 && res.statusCode < 300
              ? null
              : 'HTTP ${res.statusCode}',
        );
      } on TimeoutException {
        return AssetResult(uri.toString(), error: 'timeout');
      } catch (e) {
        return AssetResult(uri.toString(), error: e is SocketException ? 'koneksi gagal' : '$e');
      } finally {
        client.close(force: true);
      }
    }
    return AssetResult(uri.toString(), error: 'terlalu banyak redirect');
  };
}

/// Mengunduh [urls] secara paralel dengan batas jumlah dan ukuran total.
/// Aset di luar batas dicatat sebagai gagal tanpa diunduh.
Future<List<AssetResult>> downloadAssets(
  List<String> urls, {
  required AssetFetcher fetch,
  int maxAssets = 300,
  int maxTotalBytes = 60 * 1024 * 1024,
  int concurrency = 6,
  void Function(int done, int total)? onProgress,
}) async {
  final results = List<AssetResult?>.filled(urls.length, null);
  final n = urls.length < maxAssets ? urls.length : maxAssets;
  for (var i = n; i < urls.length; i++) {
    results[i] = AssetResult(urls[i], error: 'melebihi batas jumlah aset');
  }
  var next = 0;
  var done = 0;
  var total = 0;

  Future<void> worker() async {
    while (true) {
      final i = next++;
      if (i >= n) return;
      AssetResult r;
      try {
        r = await fetch(Uri.parse(urls[i]));
      } catch (e) {
        r = AssetResult(urls[i], error: '$e');
      }
      if (r.ok) {
        if (total + r.bytes!.length > maxTotalBytes) {
          r = AssetResult(urls[i], status: r.status, error: 'melebihi batas total ukuran');
        } else {
          total += r.bytes!.length;
        }
      }
      results[i] = r;
      done++;
      onProgress?.call(done, n);
    }
  }

  final workers = n < concurrency ? n : concurrency;
  await Future.wait(List.generate(workers, (_) => worker()));
  return results.whereType<AssetResult>().toList();
}
