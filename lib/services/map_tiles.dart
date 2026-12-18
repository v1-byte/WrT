import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'net_route.dart';

/// Cache tile di disk. Kunci = host + path (tanpa query). Hanya segmen path
/// aman yang diterima, jadi URL aneh tidak bisa keluar dari folder cache.
class TileDiskCache {
  final Directory dir;
  final int maxBytes;
  final Duration maxAge;
  final Set<String> hosts;
  int _writes = 0;

  TileDiskCache(
    this.dir, {
    this.maxBytes = 80 * 1024 * 1024,
    this.maxAge = const Duration(days: 30),
    this.hosts = const {'tile.openstreetmap.org'},
  });

  static final _safe = RegExp(r'^[A-Za-z0-9._-]+$');

  /// File untuk [url]; null bila host tidak diizinkan atau path tidak aman.
  File? fileFor(Uri url) {
    if (url.scheme != 'https' || url.userInfo.isNotEmpty ||
        !hosts.contains(url.host.toLowerCase())) {
      return null;
    }
    final segs = url.pathSegments.where((s) => s.isNotEmpty).toList();
    // OSM XYZ tiles berbentuk /{z}/{x}/{y}.{format}; tiga segmen juga
    // menolak traversal yang sudah dinormalisasi oleh Uri.parse.
    if (segs.length != 3 ||
        !RegExp(r'^\d+$').hasMatch(segs[0]) ||
        !RegExp(r'^\d+$').hasMatch(segs[1]) ||
        !RegExp(r'^\d+\.(png|jpe?g|webp)$', caseSensitive: false)
            .hasMatch(segs[2])) {
      return null;
    }
    for (final s in segs) {
      if (s == '.' || s == '..' || !_safe.hasMatch(s)) return null;
    }
    return File('${dir.path}/${url.host.toLowerCase()}/${segs.join('/')}');
  }

  /// Isi cache + apakah sudah lewat [maxAge].
  Future<({Uint8List bytes, bool stale})?> read(Uri url) async {
    final f = fileFor(url);
    if (f == null) return null;
    try {
      if (!await f.exists()) return null;
      final bytes = await f.readAsBytes();
      if (bytes.isEmpty) return null;
      final age = DateTime.now().difference(await f.lastModified());
      return (bytes: bytes, stale: age > maxAge);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(Uri url, Uint8List bytes) async {
    final f = fileFor(url);
    if (f == null || bytes.isEmpty) return;
    try {
      await f.parent.create(recursive: true);
      await f.writeAsBytes(bytes, flush: false);
      if (++_writes % 40 == 0) unawaited(trim());
    } catch (_) {}
  }

  Future<int> sizeBytes() async {
    var n = 0;
    try {
      if (!await dir.exists()) return 0;
      await for (final e in dir.list(recursive: true, followLinks: false)) {
        if (e is File) n += await e.length();
      }
    } catch (_) {}
    return n;
  }

  /// Hapus file tertua sampai ukuran <= 80% batas.
  Future<void> trim() async {
    try {
      if (!await dir.exists()) return;
      final files = <(File, int, DateTime)>[];
      var total = 0;
      await for (final e in dir.list(recursive: true, followLinks: false)) {
        if (e is File) {
          final len = await e.length();
          total += len;
          files.add((e, len, await e.lastModified()));
        }
      }
      if (total <= maxBytes) return;
      files.sort((a, b) => a.$3.compareTo(b.$3));
      final target = (maxBytes * 0.8).round();
      for (final f in files) {
        if (total <= target) break;
        try {
          await f.$1.delete();
          total -= f.$2;
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> clear() async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}

/// Klien yang membaca cache dulu; bila cache segar, tidak ada koneksi sama
/// sekali. Jika jaringan gagal (offline / rute diblokir), cache basi dipakai.
class CachingTileClient extends http.BaseClient {
  final http.BaseClient inner;
  final TileDiskCache cache;

  CachingTileClient(this.inner, this.cache);

  http.StreamedResponse _ok(Uint8List bytes, http.BaseRequest req) =>
      http.StreamedResponse(
        Stream.value(bytes),
        200,
        contentLength: bytes.length,
        request: req,
        headers: const {'content-type': 'image/png', 'x-wrt-cache': 'hit'},
      );

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.method != 'GET') return inner.send(request);
    final hit = await cache.read(request.url);
    if (hit != null && !hit.stale) return _ok(hit.bytes, request);
    try {
      final res = await inner.send(request);
      if (res.statusCode == 200) {
        final bytes = await res.stream.toBytes();
        await cache.write(request.url, bytes);
        return http.StreamedResponse(
          Stream.value(bytes),
          200,
          contentLength: bytes.length,
          request: request,
          headers: res.headers,
        );
      }
      if (hit != null) return _ok(hit.bytes, request);
      return res;
    } catch (_) {
      if (hit != null) return _ok(hit.bytes, request);
      rethrow;
    }
  }

  @override
  void close() => inner.close();
}

/// Penyedia tile + akses ke cache untuk layar Lokasi / Pengaturan.
class MapTileKit {
  final NetworkTileProvider provider;
  final TileDiskCache? cache;
  final http.BaseClient _client;

  MapTileKit._(this.provider, this.cache, this._client);

  static Future<MapTileKit> create({
    required RouteResolver resolve,
    required bool cacheEnabled,
    Directory? cacheDir,
  }) async {
    final routed = RoutedHttpClient(resolve);
    TileDiskCache? cache;
    http.BaseClient client = routed;
    if (cacheEnabled) {
      final base = cacheDir ?? Directory('${(await getApplicationSupportDirectory()).path}/tiles');
      cache = TileDiskCache(base);
      client = CachingTileClient(routed, cache);
    }
    return MapTileKit._(NetworkTileProvider(httpClient: client), cache, client);
  }

  void dispose() => _client.close();
}

/// Cache tanpa membuat klien (untuk tampilan ukuran / hapus di Pengaturan).
Future<TileDiskCache> openTileCache() async => TileDiskCache(
      Directory('${(await getApplicationSupportDirectory()).path}/tiles'),
    );
