import 'dart:convert';
import 'asset_downloader.dart';
import 'network_diagnostics.dart' show WebViewErrorLog;

class OfflineAsset {
  final String url;
  final String file; // mis. assets/001-logo.png
  final List<int> bytes;
  const OfflineAsset(this.url, this.file, this.bytes);
}

class OfflinePackage {
  final String html;
  final String? htmlJs;
  final List<String> css;
  final List<OfflineAsset> assets;
  final List<Map<String, dynamic>> manifest;

  const OfflinePackage({
    required this.html,
    this.htmlJs,
    required this.css,
    required this.assets,
    required this.manifest,
  });

  int get downloaded => assets.length;
  int get failed => manifest.length - assets.length;
  int get totalBytes => assets.fold(0, (a, b) => a + b.bytes.length);
}

final _urlRe = RegExp(r'''url\(\s*(["']?)([^"')]+?)\1\s*\)''', caseSensitive: false);
final _importRe = RegExp(r'''@import\s+(["'])([^"']+)\1''', caseSensitive: false);

Uri? _resolve(Uri base, String raw) {
  final t = raw.trim();
  if (t.isEmpty || t.startsWith('data:') || t.startsWith('#') || t.startsWith('about:')) {
    return null;
  }
  try {
    final u = base.resolve(t);
    if ((u.scheme != 'http' && u.scheme != 'https') || u.host.isEmpty) return null;
    return u.removeFragment();
  } catch (_) {
    return null;
  }
}

/// URL absolut dari `url(...)` dan `@import "..."` di teks CSS/HTML.
List<String> extractCssUrls(String text, Uri base) {
  final out = <String>[];
  for (final m in _urlRe.allMatches(text)) {
    final u = _resolve(base, m[2]!);
    if (u != null) out.add(u.toString());
  }
  for (final m in _importRe.allMatches(text)) {
    final u = _resolve(base, m[2]!);
    if (u != null) out.add(u.toString());
  }
  return out;
}

/// Semua URL aset yang layak diunduh dari snapshot (urut, tanpa duplikat).
/// Stylesheet yang sudah disimpan di css/ dan permintaan fetch/XHR dilewati.
List<String> collectAssetUrls(Map<String, dynamic> s) {
  final styles = (s['styles'] as List?) ?? const [];
  final styleHrefs = <String>{
    for (final st in styles)
      if (st is Map) '${st['href']}',
  };
  final out = <String>{};

  void add(Object? raw) {
    if (raw is! String) return;
    final p = Uri.tryParse(raw);
    if (p == null || (p.scheme != 'http' && p.scheme != 'https') || p.host.isEmpty) {
      return;
    }
    final clean = p.removeFragment().toString();
    if (styleHrefs.contains(clean) || styleHrefs.contains(raw)) return;
    out.add(clean);
  }

  for (final a in (s['assets'] as List?) ?? const []) {
    if (a is Map) add(a['u']);
  }
  for (final sc in (s['scripts'] as List?) ?? const []) {
    add(sc);
  }
  const skipTypes = {'fetch', 'xmlhttprequest', 'beacon'};
  for (final r in (s['resources'] as List?) ?? const []) {
    if (r is Map && !skipTypes.contains(r['type'])) add(r['u']);
  }
  // URL yang terlihat di level jaringan WebView (termasuk fetch/XHR milik
  // game: audio, atlas, json, wasm). Hanya yang berekstensi aset dikenal,
  // supaya endpoint API tidak ikut terunduh.
  for (final u in (s['extraUrls'] as List?) ?? const []) {
    if (u is String && _assetExtRe.hasMatch(Uri.tryParse(u)?.path ?? '')) add(u);
  }
  for (final st in styles) {
    if (st is! Map) continue;
    final base = Uri.tryParse('${st['href']}');
    if (base == null) continue;
    for (final u in extractCssUrls('${st['text'] ?? ''}', base)) {
      add(u);
    }
  }
  final page = Uri.tryParse('${s['url'] ?? ''}');
  if (page != null && page.hasScheme) {
    for (final u in extractCssUrls('${s['html'] ?? ''}', page)) {
      add(u);
    }
  }
  return out.toList();
}

/// Mengganti `url(...)` / `@import` yang aset-nya sudah diunduh dengan
/// path lokal ([prefix] = '' untuk HTML, '../' untuk berkas di css/).
String rewriteCssUrls(
    String css, Uri base, Map<String, String> local, String prefix) {
  String sub(String raw, String fallback) {
    final u = _resolve(base, raw);
    final f = u == null ? null : local[u.toString()];
    return f == null ? fallback : '$prefix$f';
  }

  var out = css.replaceAllMapped(_urlRe, (m) {
    final q = m[1]!;
    final r = sub(m[2]!, m[2]!);
    return 'url($q$r$q)';
  });
  out = out.replaceAllMapped(_importRe, (m) {
    final q = m[1]!;
    return '@import $q${sub(m[2]!, m[2]!)}$q';
  });
  return out;
}

/// Mengganti URL absolut di atribut HTML (src, href, srcset, poster, ...).
String rewriteHtmlAttrs(String html, Map<String, String> local) {
  final urls = local.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
  var out = html;
  for (final u in urls) {
    final file = local[u]!;
    for (final form in {u, u.replaceAll('&', '&amp;')}) {
      final re = RegExp('(?<=["\'\\s,(])${RegExp.escape(form)}(?=["\'\\s,)])');
      out = out.replaceAll(re, file);
    }
  }
  return out;
}

const _extByType = {
  'image/png': 'png',
  'image/jpeg': 'jpg',
  'image/gif': 'gif',
  'image/webp': 'webp',
  'image/avif': 'avif',
  'image/svg+xml': 'svg',
  'image/x-icon': 'ico',
  'image/vnd.microsoft.icon': 'ico',
  'text/css': 'css',
  'text/javascript': 'js',
  'application/javascript': 'js',
  'application/json': 'json',
  'font/woff2': 'woff2',
  'font/woff': 'woff',
  'font/ttf': 'ttf',
  'font/otf': 'otf',
  'video/mp4': 'mp4',
  'video/webm': 'webm',
  'audio/mpeg': 'mp3',
  'audio/ogg': 'ogg',
  'audio/wav': 'wav',
  'audio/x-wav': 'wav',
  'audio/mp4': 'm4a',
  'audio/aac': 'aac',
  'audio/webm': 'webm',
  'application/wasm': 'wasm',
  'model/gltf-binary': 'glb',
  'model/gltf+json': 'gltf',
};

String assetFileName(int index, String url, String? contentType) {
  final uri = Uri.tryParse(url);
  var base = (uri != null && uri.pathSegments.isNotEmpty) ? uri.pathSegments.last : '';
  base = base.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');
  if (base.length > 40) base = base.substring(base.length - 40);
  if (base.isEmpty || base == '-') base = 'file';
  if (!base.contains('.')) {
    final ext = _extByType[contentType];
    if (ext != null) base = '$base.$ext';
  }
  return '${index.toString().padLeft(3, '0')}-$base';
}

bool _isScript(String url, String? ct, Set<String> scriptUrls) {
  if (scriptUrls.contains(url)) return true;
  final t = (ct ?? '').toLowerCase();
  if (t.contains('javascript') || t.contains('ecmascript')) return true;
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  return path.endsWith('.js') || path.endsWith('.mjs');
}

const _assetExts =
    'png|jpe?g|gif|webp|avif|svg|ico|bmp|css|m?js|json|woff2?|ttf|otf|'
    'mp4|webm|mp3|ogg|oga|wav|m4a|aac|opus|flac|wasm|glb|gltf|fbx|atlas|'
    'bin|data|pak|pck|unity3d|assetbundle|xml|txt|ktx2?|basis|dds|tmx|tsx|fnt|mtl|obj';
final _assetExtRe = RegExp('\\.(?:$_assetExts)\$', caseSensitive: false);

final _absUrlRe = RegExp(
  r'''https?://[A-Za-z0-9.\-]+(?::\d+)?/[^\s"'<>\\)(,;]*?\.(?:png|jpe?g|gif|webp|avif|svg|ico|bmp|css|m?js|json|woff2?|ttf|otf|mp4|webm|mp3|ogg|oga|wav|m4a|aac|opus|flac|wasm|glb|gltf|atlas|bin|data|pak|pck|unity3d|assetbundle)(?![A-Za-z0-9_])(?:\?[^\s"'<>\\)(,;]*)?''',
  caseSensitive: false,
);

/// URL mutlak bertuliskan ekstensi aset di dalam JS/CSS yang sudah diunduh dan
/// skrip inline, yang belum ada di [known]. URL yang disusun saat jalan
/// (mis. 'https://x/' + nama) tidak terdeteksi.
List<String> discoverMoreUrls(
  List<AssetResult> results,
  Map<String, dynamic> snapshot,
  Set<String> known,
) {
  final texts = <String>[];
  for (final r in results) {
    if (!r.ok) continue;
    final t = (r.contentType ?? '').toLowerCase();
    final path = Uri.tryParse(r.url)?.path.toLowerCase() ?? '';
    final textual = t.contains('javascript') ||
        t.contains('ecmascript') ||
        t.contains('css') ||
        path.endsWith('.js') ||
        path.endsWith('.mjs') ||
        path.endsWith('.css');
    if (!textual) continue;
    final b = r.bytes!;
    texts.add(utf8.decode(b.length > 2000000 ? b.sublist(0, 2000000) : b,
        allowMalformed: true));
  }
  for (final sc in (snapshot['inlineScripts'] as List?) ?? const []) {
    if (sc is Map) texts.add('${sc['text'] ?? ''}');
  }
  final out = <String>{};
  for (final raw in texts) {
    final text = raw.replaceAll(r'\/', '/');
    for (final m in _absUrlRe.allMatches(text)) {
      final p = Uri.tryParse(m[0]!);
      if (p == null || p.host.isEmpty) continue;
      final clean = p.removeFragment().toString();
      if (!known.contains(clean)) out.add(clean);
    }
  }
  return out.toList();
}

/// Mengunduh aset snapshot dalam dua putaran: yang tampak di DOM/CSS/resource,
/// lalu URL mutlak yang tertulis di dalam JS/CSS hasil putaran pertama.
/// Batas jumlah dan ukuran berlaku untuk keduanya sekaligus.
Future<List<AssetResult>> downloadAllAssets(
  Map<String, dynamic> snapshot, {
  required AssetFetcher fetch,
  int maxAssets = 300,
  int maxTotalBytes = 60 * 1024 * 1024,
  void Function(int done, int total)? onProgress,
}) async {
  final urls = collectAssetUrls(snapshot);
  final first = await downloadAssets(urls,
      fetch: fetch,
      maxAssets: maxAssets,
      maxTotalBytes: maxTotalBytes,
      onProgress: onProgress);
  final used = first.fold<int>(0, (a, r) => a + (r.ok ? r.bytes!.length : 0));
  final slots = maxAssets - first.length;
  if (slots <= 0 || used >= maxTotalBytes) return first;

  final more = discoverMoreUrls(first, snapshot, {...urls});
  if (more.isEmpty) return first;
  final second = await downloadAssets(more,
      fetch: fetch,
      maxAssets: slots,
      maxTotalBytes: maxTotalBytes - used,
      onProgress: onProgress);
  return [...first, ...second];
}

/// Menyusun paket offline: berkas aset, HTML/CSS yang sudah ditulis ulang,
/// dan manifest (URL tanpa query). JS eksternal masuk ke js/, sisanya assets/.
OfflinePackage packageAssets(Map<String, dynamic> s, List<AssetResult> results) {
  final scriptUrls = <String>{
    for (final u in (s['scripts'] as List?) ?? const [])
      if (Uri.tryParse('$u') != null) Uri.parse('$u').removeFragment().toString(),
  };
  final local = <String, String>{};
  final assets = <OfflineAsset>[];
  final manifest = <Map<String, dynamic>>[];

  for (var i = 0; i < results.length; i++) {
    final r = results[i];
    if (r.ok) {
      final dir = _isScript(r.url, r.contentType, scriptUrls) ? 'js' : 'assets';
      final file = '$dir/${assetFileName(i, r.url, r.contentType)}';
      local[r.url] = file;
      assets.add(OfflineAsset(r.url, file, r.bytes!));
      manifest.add({
        'url': WebViewErrorLog.sanitizeUrl(r.url),
        'file': file,
        'status': r.status,
        'bytes': r.bytes!.length,
        'contentType': r.contentType,
      });
    } else {
      manifest.add({
        'url': WebViewErrorLog.sanitizeUrl(r.url),
        'status': r.status,
        'error': r.error ?? 'gagal',
      });
    }
  }

  final page = Uri.tryParse('${s['url'] ?? ''}');
  String rewriteHtml(String raw) {
    var h = rewriteHtmlAttrs(raw, local);
    if (page != null && page.hasScheme) h = rewriteCssUrls(h, page, local, '');
    return h;
  }

  final html = rewriteHtml('${s['html'] ?? ''}');
  final rawJs = s['htmlJs'];
  final htmlJs = rawJs is String && rawJs.isNotEmpty ? rewriteHtml(rawJs) : null;

  final css = <String>[];
  for (final st in (s['styles'] as List?) ?? const []) {
    if (st is! Map) {
      css.add('');
      continue;
    }
    final text = '${st['text'] ?? ''}';
    final base = Uri.tryParse('${st['href']}');
    css.add(base == null ? text : rewriteCssUrls(text, base, local, '../'));
  }

  return OfflinePackage(
      html: html, htmlJs: htmlJs, css: css, assets: assets, manifest: manifest);
}
