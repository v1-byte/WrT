import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'network_diagnostics.dart' show WebViewErrorLog;
import 'offline_package.dart';

/// Menjalankan JavaScript di halaman (diisi oleh layar WebView / probe).
typedef RunJs = Future<void> Function(String js);

/// Pengganti `WrtRec.postMessage` (channel webview_flutter) untuk
/// flutter_inappwebview: diteruskan ke handler `WrtRec`. Dipasang sebagai
/// skrip dokumen-awal supaya ada sebelum kait rekam dipasang.
const recorderChannelShim = r"""
(function(){
  if (window.WrtRec) return;
  window.WrtRec = {postMessage: function(m){
    try { window.flutter_inappwebview.callHandler('WrtRec', m); } catch(e){}
  }};
})();
""";

// ---------------------------------------------------------------------------
// Skrip JS yang disuntikkan ke halaman
// ---------------------------------------------------------------------------

/// Skrip perekam. Token acak dipasang di closure (bukan di window) supaya
/// skrip halaman tidak bisa memalsukan pesan ke channel `WrtRec`.
class RecorderScripts {
  RecorderScripts._();

  /// Mengait fetch dan XMLHttpRequest. Tiap permintaan dikirim ke Dart saat
  /// selesai, jadi tetap tercatat walau halaman berpindah. Header, cookie, dan
  /// isi permintaan TIDAK dicatat; isi respons hanya bila bertipe JSON.
  static String install(String token) => _install.replaceFirst('__TOKEN__', token);

  /// Melepas kait dan mengembalikan fetch/XHR asli.
  static const String uninstall = r'''
(function(){try{
if(window.__wrtOF)window.fetch=window.__wrtOF;
if(window.__wrtXO)XMLHttpRequest.prototype.open=window.__wrtXO;
if(window.__wrtXS)XMLHttpRequest.prototype.send=window.__wrtXS;
}catch(e){}})();
''';

  /// Mengambil snapshot halaman (HTML tanpa <script>, CSS terpisah, daftar
  /// resource) dan mengirimnya ke channel `WrtRec`.
  static String snapshot(String token) => _snapshot.replaceFirst('__TOKEN__', token);

  static const String _install = r'''
(function(token){
  var CAP=200000;
  function abs(u){try{return new URL(u,location.href).href;}catch(e){return String(u);}}
  function post(o){o.t=token;try{WrtRec.postMessage(JSON.stringify(o));}catch(e){}}
  function push(e){post({kind:'req',data:e});}
  var of=window.__wrtOF||(window.__wrtOF=window.fetch);
  if(of){
    window.fetch=function(input,init){
      var t0=Date.now();
      var p=of.apply(this,arguments);
      var url='',method='GET';
      try{
        url=typeof input==='string'?input:((input&&input.url)||String(input));
        method=(init&&init.method)||(input&&input.method)||'GET';
      }catch(e){}
      return p.then(function(res){
        try{
          var ct=res.headers.get('content-type')||'';
          var e={ts:new Date(t0).toISOString(),m:String(method).toUpperCase(),u:abs(url),s:res.status,ct:ct,ms:Date.now()-t0};
          if(/json/i.test(ct)){
            res.clone().text().then(function(b){e.b=b.length>CAP?null:b;e.trunc=b.length>CAP;push(e);}).catch(function(){push(e);});
          }else{push(e);}
        }catch(x){}
        return res;
      });
    };
  }
  var xo=window.__wrtXO||(window.__wrtXO=XMLHttpRequest.prototype.open);
  var xs=window.__wrtXS||(window.__wrtXS=XMLHttpRequest.prototype.send);
  XMLHttpRequest.prototype.open=function(m,u){
    this.__w={m:String(m).toUpperCase(),u:abs(u)};
    return xo.apply(this,arguments);
  };
  XMLHttpRequest.prototype.send=function(){
    var x=this,t0=Date.now();
    if(x.__w){x.addEventListener('loadend',function(){try{
      var ct=x.getResponseHeader('content-type')||'';
      var e={ts:new Date(t0).toISOString(),m:x.__w.m,u:x.__w.u,s:x.status,ct:ct,ms:Date.now()-t0};
      if(/json/i.test(ct)&&(x.responseType===''||x.responseType==='text')){
        var b=x.responseText||'';e.b=b.length>CAP?null:b;e.trunc=b.length>CAP;
      }
      push(e);
    }catch(_){}});}
    return xs.apply(this,arguments);
  };
})('__TOKEN__');
''';

  static const String _snapshot = r'''
(async function(token){
  function post(o){o.t=token;try{WrtRec.postMessage(JSON.stringify(o));}catch(e){}}
  try{
    var CSSCAP=500000;
    var f=window.__wrtOF||window.fetch;
    var clone=document.documentElement.cloneNode(true);
    var links=[].slice.call(document.querySelectorAll('link[rel~="stylesheet"][href]'));
    var cl=clone.querySelectorAll('link[rel~="stylesheet"][href]');
    var styles=[];
    for(var i=0;i<links.length&&i<cl.length;i++){
      var href=links[i].href,text=null;
      try{var r=await f.call(window,href,{credentials:'omit'});if(r.ok)text=await r.text();}catch(e){}
      if(text===null){
        try{var sh=links[i].sheet;if(sh)text=[].slice.call(sh.cssRules).map(function(x){return x.cssText;}).join('\n');}catch(e){}
      }
      if(text!==null){
        styles.push({href:href,text:text.slice(0,CSSCAP)});
        cl[i].setAttribute('href','css/style-'+(styles.length-1)+'.css');
      }
    }
    clone.querySelectorAll('[src],[href],[poster]').forEach(function(e){
      ['src','href','poster'].forEach(function(a){
        var v=e.getAttribute(a);
        if(v&&!/^(css\/style-|#|data:|javascript:|mailto:|tel:|about:)/i.test(v)){
          try{e.setAttribute(a,new URL(v,location.href).href);}catch(_){}
        }
      });
    });
    clone.querySelectorAll('[srcset]').forEach(function(e){
      var v=e.getAttribute('srcset').split(',').map(function(c){
        var p=c.trim().split(/\s+/);
        if(p[0]){try{p[0]=new URL(p[0],location.href).href;}catch(_){}}
        return p.join(' ');
      }).join(', ');
      e.setAttribute('srcset',v);
    });
    var assets=[],seen={};
    function addA(u,k){
      if(!u)return;
      try{u=new URL(u,location.href).href;}catch(e){return;}
      if(!/^https?:/i.test(u)||seen[u])return;
      seen[u]=1;assets.push({u:u,k:k});
    }
    function srcs(v){return String(v||'').split(',').map(function(x){return x.trim().split(/\s+/)[0];}).filter(Boolean);}
    document.querySelectorAll('img,source,video,audio,input[type=image],embed,track').forEach(function(e){
      addA(e.currentSrc||e.getAttribute('src'),'media');
      addA(e.getAttribute('poster'),'media');
      srcs(e.getAttribute('srcset')).forEach(function(u){addA(u,'media');});
    });
    document.querySelectorAll('link[href]').forEach(function(l){
      var r=(l.getAttribute('rel')||'').toLowerCase();
      if(/icon|preload|manifest|image_src/.test(r)&&!/stylesheet/.test(r))addA(l.getAttribute('href'),'link');
    });
    var head=clone.querySelector('head');
    if(head&&!head.querySelector('meta[charset]')){
      var m=document.createElement('meta');m.setAttribute('charset','utf-8');head.insertBefore(m,head.firstChild);
    }
    var htmlJs='<!DOCTYPE html>\n'+clone.outerHTML;
    clone.querySelectorAll('script,noscript').forEach(function(n){n.remove();});
    var inline=[].slice.call(document.scripts).filter(function(s){return !s.src&&s.textContent;}).slice(0,200).map(function(s){
      return {type:s.type||'',text:s.textContent.slice(0,500000)};
    });
    var resources=[];
    try{
      resources=performance.getEntriesByType('resource').slice(0,2000).map(function(e){
        return {u:e.name,type:e.initiatorType,ms:Math.round(e.duration),size:e.transferSize||0};
      });
    }catch(e){}
    var scripts=[].slice.call(document.scripts).map(function(s){return s.src;}).filter(Boolean);
    post({kind:'snapshot',data:{
      url:location.href,title:document.title,ua:navigator.userAgent,
      viewport:{w:window.innerWidth,h:window.innerHeight},
      html:'<!DOCTYPE html>\n'+clone.outerHTML,
      htmlJs:htmlJs,inlineScripts:inline,
      styles:styles,resources:resources,scripts:scripts,assets:assets
    }});
  }catch(e){post({kind:'error',message:String(e)});}
})('__TOKEN__');
''';
}

// ---------------------------------------------------------------------------
// Perekam
// ---------------------------------------------------------------------------

class RecordingData {
  final Map<String, dynamic> snapshot;
  final List<Map<String, dynamic>> requests;
  final DateTime startedAt;
  final DateTime endedAt;

  const RecordingData({
    required this.snapshot,
    required this.requests,
    required this.startedAt,
    required this.endedAt,
  });
}

class RecordingException implements Exception {
  final String message;
  const RecordingException(this.message);

  @override
  String toString() => message;
}

/// Mengubah satu entri mentah dari JS menjadi bentuk yang disimpan.
/// URL dibersihkan dari query/fragment/userinfo. Isi JSON di-parse bila valid.
Map<String, dynamic>? normalizeRequest(Object? raw) {
  if (raw is! Map) return null;
  final url = raw['u'];
  if (url is! String || url.isEmpty) return null;
  Object? body;
  final b = raw['b'];
  if (b is String) {
    try {
      body = jsonDecode(b);
    } catch (_) {
      body = b;
    }
  }
  return {
    'time': raw['ts'],
    'method': raw['m'],
    'url': WebViewErrorLog.sanitizeUrl(url),
    'status': raw['s'],
    'contentType': raw['ct'],
    'durationMs': raw['ms'],
    if (b is String) 'body': body,
    if (raw['trunc'] == true) 'bodyOmitted': 'lebih dari 200 KB',
  };
}

class PageRecorder extends ChangeNotifier {
  static const maxRequests = 500;
  static const maxBodyBytes = 8 * 1024 * 1024;
  static const snapshotTimeout = Duration(seconds: 25);

  bool recording = false;
  DateTime? startedAt;
  final List<Map<String, dynamic>> _requests = [];
  int _bodyBytes = 0;
  String _token = '';
  Completer<Map<String, dynamic>>? _snap;

  int get requestCount => _requests.length;

  static String _newToken() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Future<void> start(RunJs c) async {
    _begin(_newToken());
    try {
      await c(RecorderScripts.install(_token));
    } catch (e) {
      recording = false;
      notifyListeners();
      throw RecordingException('Gagal memasang perekam di halaman: $e');
    }
  }

  void _begin(String token) {
    _token = token;
    _requests.clear();
    _bodyBytes = 0;
    startedAt = DateTime.now();
    recording = true;
    notifyListeners();
  }

  /// Hanya untuk tes.
  @visibleForTesting
  void debugBegin(String token) => _begin(token);

  /// Dipanggil setiap halaman selesai dimuat: dokumen baru kehilangan kait.
  Future<void> reinstall(RunJs c) async {
    if (!recording) return;
    try {
      await c(RecorderScripts.install(_token));
    } catch (_) {}
  }

  /// Pesan dari channel `WrtRec`. Pesan tanpa token yang cocok diabaikan.
  void onMessage(String raw) {
    if (!recording) return;
    Object? m;
    try {
      m = jsonDecode(raw);
    } catch (_) {
      return;
    }
    if (m is! Map || m['t'] != _token) return;
    switch (m['kind']) {
      case 'req':
        if (_requests.length >= maxRequests) return;
        final e = normalizeRequest(m['data']);
        if (e == null) return;
        if (e.containsKey('body')) {
          final size = jsonEncode(e['body']).length;
          if (_bodyBytes + size > maxBodyBytes) {
            e.remove('body');
            e['bodyOmitted'] = 'batas total isi rekaman tercapai';
          } else {
            _bodyBytes += size;
          }
        }
        _requests.add(e);
        notifyListeners();
      case 'snapshot':
        final d = m['data'];
        if (d is Map && _snap != null && !_snap!.isCompleted) {
          _snap!.complete(Map<String, dynamic>.from(d));
        }
      case 'error':
        if (_snap != null && !_snap!.isCompleted) {
          _snap!.completeError(RecordingException('${m['message']}'));
        }
    }
  }

  /// Mengambil snapshot halaman saat ini, melepas kait, dan menghentikan
  /// rekaman. Bila gagal, rekaman TETAP berjalan supaya bisa dicoba lagi.
  Future<RecordingData> finish(RunJs c) async {
    if (!recording) throw const RecordingException('Tidak sedang merekam.');
    final snap = Completer<Map<String, dynamic>>();
    _snap = snap;
    try {
      await c(RecorderScripts.snapshot(_token));
      final data = await snap.future.timeout(snapshotTimeout);
      try {
        await c(RecorderScripts.uninstall);
      } catch (_) {}
      final out = RecordingData(
        snapshot: data,
        requests: List.of(_requests),
        startedAt: startedAt ?? DateTime.now(),
        endedAt: DateTime.now(),
      );
      recording = false;
      _requests.clear();
      _bodyBytes = 0;
      notifyListeners();
      return out;
    } on TimeoutException {
      throw const RecordingException('Snapshot halaman timeout.');
    } finally {
      _snap = null;
    }
  }

  /// Membuang rekaman tanpa menyimpan.
  Future<void> cancel(RunJs c) async {
    try {
      await c(RecorderScripts.uninstall);
    } catch (_) {}
    recording = false;
    _requests.clear();
    _bodyBytes = 0;
    notifyListeners();
  }
}

// ---------------------------------------------------------------------------
// Kemasan ZIP
// ---------------------------------------------------------------------------

String _two(int n) => n.toString().padLeft(2, '0');

/// `wrt-rec-<host>-<yyyyMMdd-HHmmss>.zip`; host hanya [a-z0-9.-].
String recordingFileName(String url, DateTime at) {
  final host = (Uri.tryParse(url)?.host ?? '')
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9.-]'), '-');
  final stamp = '${at.year}${_two(at.month)}${_two(at.day)}-'
      '${_two(at.hour)}${_two(at.minute)}${_two(at.second)}';
  return 'wrt-rec-${host.isEmpty ? 'halaman' : host}-$stamp.zip';
}

/// Menyusun ZIP: index.html, css/style-N.css, data/page.json,
/// data/requests.json, data/resources.json, README.txt.
List<int> buildRecordingZip(RecordingData rec, {OfflinePackage? offline}) {
  final s = rec.snapshot;
  final archive = Archive();
  void add(String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  const enc = JsonEncoder.withIndent('  ');
  final html = (s['html'] as String?) ?? '';
  final styles = (s['styles'] as List?) ?? const [];
  final resources = (s['resources'] as List?) ?? const [];
  final scripts = (s['scripts'] as List?) ?? const [];
  final pageUrl = (s['url'] as String?) ?? '';

  add('index.html', offline?.html ?? html);
  final htmlJs = offline?.htmlJs ?? (s['htmlJs'] as String?) ?? '';
  if (htmlJs.isNotEmpty) add('index-with-scripts.html', htmlJs);
  final inlineScripts = (s['inlineScripts'] as List?) ?? const [];
  for (var i = 0; i < inlineScripts.length; i++) {
    final sc = inlineScripts[i];
    add('js/inline-$i.js', sc is Map ? '${sc['text'] ?? ''}' : '');
  }
  for (var i = 0; i < styles.length; i++) {
    final st = styles[i];
    final original = st is Map ? '${st['text'] ?? ''}' : '';
    add('css/style-$i.css',
        (offline != null && i < offline.css.length) ? offline.css[i] : original);
  }
  if (offline != null) {
    for (final a in offline.assets) {
      archive.addFile(ArchiveFile(a.file, a.bytes.length, a.bytes));
    }
    add('data/assets.json', enc.convert(offline.manifest));
  }

  final jsonBodies = rec.requests.where((r) => r.containsKey('body')).length;
  add(
    'data/page.json',
    enc.convert({
      'url': WebViewErrorLog.sanitizeUrl(pageUrl),
      'title': s['title'],
      'startedAt': rec.startedAt.toIso8601String(),
      'endedAt': rec.endedAt.toIso8601String(),
      'userAgent': s['userAgent'] ?? s['ua'],
      'viewport': s['viewport'],
      'counts': {
        'requests': rec.requests.length,
        'jsonBodies': jsonBodies,
        'styleSheets': styles.length,
        'resources': resources.length,
        'scripts': scripts.length,
        'inlineScripts': inlineScripts.length,
        if (offline != null) 'assetsDownloaded': offline.downloaded,
        if (offline != null) 'assetsFailed': offline.failed,
        if (offline != null) 'assetsBytes': offline.totalBytes,
      },
      'stylesheets': [
        for (var i = 0; i < styles.length; i++)
          {
            'file': 'css/style-$i.css',
            'source': styles[i] is Map
                ? WebViewErrorLog.sanitizeUrl('${(styles[i] as Map)['href']}')
                : null,
          },
      ],
    }),
  );
  add('data/requests.json', enc.convert(rec.requests));
  add(
    'data/resources.json',
    enc.convert({
      'resources': [
        for (final r in resources)
          if (r is Map)
            {
              'url': WebViewErrorLog.sanitizeUrl('${r['u']}'),
              'type': r['type'],
              'durationMs': r['ms'],
              'transferBytes': r['size'],
            },
      ],
      'scripts': [for (final u in scripts) WebViewErrorLog.sanitizeUrl('$u')],
    }),
  );
  add('README.txt', _readme);

  final out = ZipEncoder().encode(archive);
  return out ?? const <int>[];
}

const _readme = '''Rekaman halaman WRT
===================

index.html            Snapshot DOM saat rekaman dihentikan, TANPA skrip (aman dibuka
                      offline). Stylesheet eksternal dipindah ke css/.
index-with-scripts.html  Snapshot yang sama dengan semua <script> tetap ada. JS
                      eksternal yang berhasil diunduh diarahkan ke js/. Membuka
                      berkas ini menjalankan kode situs dan bisa memicu
                      permintaan jaringan (pelacak, iklan): buka hanya untuk
                      analisis, sebaiknya tanpa internet.
js/inline-N.js        Isi tiap <script> inline. js/NNN-nama.js = JS eksternal.
css/style-N.css       Stylesheet eksternal halaman. <style> inline tetap di HTML.
data/page.json        Metadata: URL (tanpa query), judul, waktu, user agent.
data/requests.json    Permintaan fetch/XHR selama merekam: metode, URL (tanpa
                      query), status, tipe, durasi, dan isi bila JSON (maks.
                      200 KB per respons).
data/resources.json   Daftar resource yang dimuat halaman dan URL skripnya.
assets/               (Bila opsi unduh aset dipilih) gambar, font, dll. yang
                      diunduh; JS eksternal masuk ke js/. HTML dan CSS sudah diarahkan ke berkas ini.
data/assets.json      Daftar aset: berkas lokal, atau alasan gagal.

Yang TIDAK direkam: cookie, header, isi permintaan, isi respons non-JSON,
dan nilai yang Anda ketik di formulir. Perhatikan bahwa HTML dan isi JSON bisa
memuat data pribadi atau token dari halaman itu sendiri. Periksa sebelum
membagikan berkas ini.

Aset diunduh oleh app (bukan WebView) lewat proxy profil bila ada, tanpa cookie,
maks. 300 berkas, 5 MB per berkas, 60 MB total. Alamat jaringan lokal diblokir.
Aset di dalam CSS yang diimpor CSS lain tidak ikut diikuti. URL
mutlak (http/https) yang tertulis di dalam JS/CSS/skrip inline dan berekstensi
aset ikut diunduh satu putaran tambahan; URL yang disusun oleh kode saat jalan
tidak terdeteksi.

Batasan: permintaan yang terjadi sebelum rekaman dimulai tidak tercatat
(resources.json tetap memuat daftarnya). Isi yang dibuat JavaScript setelah
snapshot tidak ikut. Halaman di dalam iframe tidak direkam.
''';
