import 'dart:convert';

/// Jenis berkas yang dikenali dari ekstensi URL.
enum AssetKind { video, audio, game, archive, document, image, stream }

extension AssetKindLabel on AssetKind {
  String get label => switch (this) {
        AssetKind.video => 'Video',
        AssetKind.audio => 'Audio',
        AssetKind.game => 'Game',
        AssetKind.archive => 'Arsip',
        AssetKind.document => 'Dokumen',
        AssetKind.image => 'Gambar',
        AssetKind.stream => 'Stream',
      };
}

/// Satu aset yang terdeteksi di halaman.
class DetectedAsset {
  final String url;
  final AssetKind kind;
  final String name;

  const DetectedAsset(this.url, this.kind, this.name);

  /// Playlist HLS/DASH berisi potongan segmen, bukan satu berkas; tidak
  /// bisa diunduh sebagai satu berkas lewat Download Manager.
  bool get downloadable => kind != AssetKind.stream;
}

const _extKinds = <String, AssetKind>{
  // video
  'mp4': AssetKind.video, 'm4v': AssetKind.video, 'mov': AssetKind.video,
  'webm': AssetKind.video, 'mkv': AssetKind.video, 'avi': AssetKind.video,
  '3gp': AssetKind.video, 'flv': AssetKind.video,
  // audio
  'mp3': AssetKind.audio, 'm4a': AssetKind.audio, 'aac': AssetKind.audio,
  'ogg': AssetKind.audio, 'opus': AssetKind.audio, 'wav': AssetKind.audio,
  'flac': AssetKind.audio, 'wma': AssetKind.audio,
  // gambar
  'jpg': AssetKind.image, 'jpeg': AssetKind.image, 'png': AssetKind.image,
  'gif': AssetKind.image, 'webp': AssetKind.image, 'svg': AssetKind.image,
  'avif': AssetKind.image, 'bmp': AssetKind.image,
  // dokumen
  'pdf': AssetKind.document, 'doc': AssetKind.document,
  'docx': AssetKind.document, 'xls': AssetKind.document,
  'xlsx': AssetKind.document, 'ppt': AssetKind.document,
  'pptx': AssetKind.document, 'txt': AssetKind.document,
  'epub': AssetKind.document, 'csv': AssetKind.document,
  // arsip
  'zip': AssetKind.archive, 'rar': AssetKind.archive, '7z': AssetKind.archive,
  'tar': AssetKind.archive, 'gz': AssetKind.archive, 'tgz': AssetKind.archive,
  'bz2': AssetKind.archive, 'xz': AssetKind.archive,
  // berkas game / aset game yang disajikan sebagai berkas biasa
  'apk': AssetKind.game, 'xapk': AssetKind.game, 'apks': AssetKind.game,
  'obb': AssetKind.game, 'pak': AssetKind.game, 'pck': AssetKind.game,
  'unity3d': AssetKind.game, 'assetbundle': AssetKind.game,
  'swf': AssetKind.game, 'wasm': AssetKind.game, 'glb': AssetKind.game,
  'gltf': AssetKind.game, 'fbx': AssetKind.game,
  // stream (hanya didaftar)
  'm3u8': AssetKind.stream, 'mpd': AssetKind.stream,
};

/// Jenis berkas dari ekstensi path URL, atau null bila bukan URL berkas
/// http(s) yang dikenali.
AssetKind? classifyAssetUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  if (uri.host.isEmpty) return null;
  final path = uri.path.toLowerCase();
  final dot = path.lastIndexOf('.');
  if (dot < 0 || dot == path.length - 1) return null;
  return _extKinds[path.substring(dot + 1)];
}

/// True bila [uri] menunjuk langsung ke berkas yang layak diunduh alih-alih
/// dibuka. Gambar hanya ikut bila [includeImages] (mis. tautan yang ditempel
/// pengguna), supaya mengetuk gambar di dalam halaman tidak membajak navigasi.
bool isDirectFileUrl(Uri uri, {bool includeImages = false}) {
  final k = classifyAssetUrl(uri.toString());
  if (k == null || k == AssetKind.stream) return false;
  if (k == AssetKind.image) return includeImages;
  return true;
}

String _nameFor(Uri uri, AssetKind kind, int index) {
  var seg = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
  try {
    seg = Uri.decodeComponent(seg);
  } catch (_) {}
  seg = seg.trim();
  if (seg.isEmpty) return 'berkas_${index + 1}';
  return seg;
}

const _kindOrder = <AssetKind>[
  AssetKind.video,
  AssetKind.audio,
  AssetKind.game,
  AssetKind.archive,
  AssetKind.document,
  AssetKind.image,
  AssetKind.stream,
];

/// Menyaring [urls] menjadi daftar aset: hanya http(s) berekstensi dikenal,
/// tanpa duplikat (fragment diabaikan), diurutkan per jenis.
List<DetectedAsset> buildAssetList(Iterable<String> urls, {int max = 500}) {
  final seen = <String>{};
  final out = <DetectedAsset>[];
  for (final raw in urls) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) continue;
    final kind = classifyAssetUrl(uri.toString());
    if (kind == null) continue;
    final key = uri.removeFragment().toString();
    if (!seen.add(key)) continue;
    out.add(DetectedAsset(key, kind, _nameFor(uri, kind, out.length)));
    if (out.length >= max) break;
  }
  out.sort((a, b) =>
      _kindOrder.indexOf(a.kind).compareTo(_kindOrder.indexOf(b.kind)));
  return out;
}

/// Mengurai hasil [collectScript]: bisa berupa string JSON atau List.
List<String> parseCollected(dynamic result) {
  try {
    final v = result is String ? jsonDecode(result) : result;
    if (v is List) return v.map((e) => '$e').toList();
  } catch (_) {}
  return const [];
}

/// JS yang dijalankan di halaman yang sedang terbuka: mengumpulkan URL dari
/// elemen media, tautan, gambar, meta og:/twitter:, JSON-LD, gaya inline, dan
/// daftar resource yang sudah dimuat. Hanya membaca; tidak mengubah halaman.
const String collectScript = r'''
(function(){
  var out=[];
  function add(u){
    try{
      if(!u||typeof u!=='string')return;
      if(/^(data|blob|javascript):/i.test(u))return;
      out.push(new URL(u,document.baseURI).href);
    }catch(e){}
  }
  function srcset(s){
    if(!s)return;
    s.split(',').forEach(function(p){add(p.trim().split(/\s+/)[0]);});
  }
  try{
    document.querySelectorAll('video,audio,source,embed,track').forEach(function(e){
      add(e.currentSrc);add(e.getAttribute('src'));add(e.getAttribute('data-src'));
      srcset(e.getAttribute('srcset'));
    });
    document.querySelectorAll('video[poster]').forEach(function(e){add(e.getAttribute('poster'));});
    document.querySelectorAll('a[href],link[href]').forEach(function(e){add(e.getAttribute('href'));});
    document.querySelectorAll('img').forEach(function(e){
      add(e.currentSrc);add(e.getAttribute('src'));add(e.getAttribute('data-src'));
      srcset(e.getAttribute('srcset'));
    });
    document.querySelectorAll('meta').forEach(function(m){
      var p=(m.getAttribute('property')||m.getAttribute('name')||'').toLowerCase();
      if(/(video|audio|image|stream)/.test(p))add(m.getAttribute('content'));
    });
    document.querySelectorAll('script[type="application/ld+json"]').forEach(function(s){
      var re=/"(?:contentUrl|embedUrl|thumbnailUrl|url)"\s*:\s*"([^"]+)"/g,m;
      while((m=re.exec(s.textContent||''))){add(m[1].replace(/\\\//g,'/'));}
    });
    document.querySelectorAll('[style*="url("]').forEach(function(e){
      var re=/url\(["']?([^"')]+)["']?\)/g,m,st=e.getAttribute('style')||'';
      while((m=re.exec(st))){add(m[1]);}
    });
  }catch(e){}
  try{
    performance.getEntriesByType('resource').forEach(function(e){add(e.name);});
  }catch(e){}
  var seen={},res=[];
  out.forEach(function(u){if(!seen[u]){seen[u]=1;res.push(u);}});
  return JSON.stringify(res.slice(0,3000));
})()
''';
