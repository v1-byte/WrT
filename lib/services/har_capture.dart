import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';

import 'page_recorder.dart' show RunJs;
import 'secret_redactor.dart';

class HarCaptureData {
  final DateTime startedAt;
  final DateTime endedAt;
  final List<Map<String, dynamic>> entries;

  /// Jumlah permintaan valid yang tidak dicatat karena batas
  /// [HarCaptureRecorder.maxEntries] sudah penuh.
  final int dropped;

  /// Satu "page" HAR per navigasi (urut waktu); tiap entri memuat `pageref`.
  final List<Map<String, dynamic>> pages;

  const HarCaptureData({
    required this.startedAt,
    required this.endedAt,
    required this.entries,
    this.dropped = 0,
    this.pages = const [],
  });

  /// Nama berkas yang disarankan: wrt_har_<domain halaman utama>_<waktu UTC>.har
  /// (tanpa karakter khusus, sehingga aman di semua penyimpanan).
  String get suggestedFileName {
    var host = '';
    for (final p in pages) {
      host = Uri.tryParse('${p['_url'] ?? ''}')?.host ?? '';
      if (host.isNotEmpty) break;
    }
    var safe = host.replaceAll(RegExp(r'[^A-Za-z0-9.-]+'), '-');
    if (safe.length > 40) safe = safe.substring(0, 40);
    String two(int n) => n.toString().padLeft(2, '0');
    final t = endedAt.toUtc();
    final stamp = '${t.year}${two(t.month)}${two(t.day)}-'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
    return safe.isEmpty ? 'wrt_har_$stamp.har' : 'wrt_har_${safe}_$stamp.har';
  }

  /// Host tiap entri (dari `request.url`).
  static String hostOf(Map<String, dynamic> entry) {
    final req = entry['request'];
    if (req is! Map) return '';
    return Uri.tryParse('${req['url']}')?.host ?? '';
  }

  /// Jumlah entri per host, terbanyak dulu.
  List<MapEntry<String, int>> hostCounts() {
    final m = <String, int>{};
    for (final e in entries) {
      final h = hostOf(e);
      m[h] = (m[h] ?? 0) + 1;
    }
    final out = m.entries.toList()
      ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
    return out;
  }

  /// Salinan tanpa entri dari [excludedHosts]. Page yang tidak lagi dirujuk
  /// entri mana pun dibuang (page pertama tetap ada bila semua kosong).
  HarCaptureData withoutHosts(Set<String> excludedHosts) {
    if (excludedHosts.isEmpty) return this;
    final kept = [for (final e in entries) if (!excludedHosts.contains(hostOf(e))) e];
    final refs = {for (final e in kept) e['pageref']};
    var keptPages = [for (final p in pages) if (refs.contains(p['id'])) p];
    if (keptPages.isEmpty && pages.isNotEmpty) keptPages = [pages.first];
    return HarCaptureData(
      startedAt: startedAt,
      endedAt: endedAt,
      entries: List.unmodifiable(kept),
      dropped: dropped,
      pages: List.unmodifiable(keptPages),
    );
  }

  /// Salinan yang hanya memuat entri yang lolos [keep]. Page yang tidak lagi
  /// dirujuk entri mana pun ikut dibuang (page pertama tetap ada bila semua kosong).
  HarCaptureData keepWhere(bool Function(Map<String, dynamic> entry) keep) {
    final kept = [for (final e in entries) if (keep(e)) e];
    final refs = {for (final e in kept) e['pageref']};
    var keptPages = [for (final p in pages) if (refs.contains(p['id'])) p];
    if (keptPages.isEmpty && pages.isNotEmpty) keptPages = [pages.first];
    return HarCaptureData(
      startedAt: startedAt,
      endedAt: endedAt,
      entries: List.unmodifiable(kept),
      dropped: dropped,
      pages: List.unmodifiable(keptPages),
    );
  }

  /// Membaca berkas .har (HAR 1.2) yang sudah tersimpan, untuk dilihat ulang
  /// atau disaring. Melempar [FormatException] bila bukan HAR.
  static HarCaptureData fromHarJson(String text) {
    final root = jsonDecode(text);
    final log = root is Map ? root['log'] : null;
    if (log is! Map || log['entries'] is! List) {
      throw const FormatException('Bukan berkas HAR (log.entries tidak ada)');
    }
    Map<String, dynamic> asMap(Object? o) =>
        o is Map ? Map<String, dynamic>.from(o) : <String, dynamic>{};
    final entries = [for (final e in log['entries'] as List) if (e is Map) asMap(e)];
    final pages = [for (final p in (log['pages'] is List ? log['pages'] as List : const [])) if (p is Map) asMap(p)];
    DateTime? t(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toUtc();
    final times = [for (final e in entries) t(e['startedDateTime'])].whereType<DateTime>().toList()..sort();
    final start = times.isNotEmpty ? times.first : (pages.isNotEmpty ? t(pages.first['startedDateTime']) : null);
    final now = DateTime.now().toUtc();
    final dropped = log['_wrtDroppedEntries'];
    return HarCaptureData(
      startedAt: start ?? now,
      endedAt: times.isNotEmpty ? times.last : (start ?? now),
      entries: List.unmodifiable(entries),
      dropped: dropped is num ? dropped.toInt() : 0,
      pages: List.unmodifiable(pages),
    );
  }
}

class _Page {
  _Page(this.id, this.at, this.url, this.title);
  final String id;
  final DateTime at;
  final String url; // sudah disanitasi
  String title;
  double onLoad = -1;
}

/// Merekam trafik yang terlihat dari dalam WebView: fetch/XHR, sendBeacon,
/// WebSocket, dokumen (lewat Navigation Timing) dan resource gambar/CSS/JS/font
/// (lewat `onLoadResource`, lihat [addResource]). Tidak menangkap trafik native
/// aplikasi lain, header yang disembunyikan WebView, atau status/header/isi
/// resource yang hanya dilaporkan `onLoadResource`.
class HarCaptureRecorder extends ChangeNotifier {
  static const maxEntries = 2000;
  static const maxBodyBytes = 4 * 1024 * 1024;
  static const _maxSingleBody = 64 * 1024;

  bool recording = false;

  /// Dijeda: hook tetap terpasang, tetapi pesan dan resource yang masuk
  /// diabaikan sampai [resume]. Navigasi tetap dicatat sebagai page.
  bool paused = false;

  /// Jumlah permintaan yang diabaikan selama jeda (info untuk pengguna).
  int ignoredWhilePaused = 0;
  DateTime? startedAt;
  String _token = '';
  // Nama properti tersembunyi (acak per perekaman) tempat skrip menyimpan
  // fungsi asli. Token TIDAK pernah ditaruh di objek window.
  String _slot = '';
  int _bodyBytes = 0;
  final List<Map<String, dynamic>> _entries = [];
  // Entri skrip yang sudah dipasangkan dengan entri onLoadResource (satu lawan
  // satu), supaya fetch/XHR yang sama tidak tercatat dua kali.
  final Set<Map<String, dynamic>> _paired = Set.identity();
  final List<_Page> _pages = [];
  HarCaptureData? _unsaved;
  int _dropped = 0;

  int get entryCount => _entries.length;

  /// Entri saat ini (sudah disamarkan): rekaman berjalan, atau yang belum disimpan.
  List<Map<String, dynamic>> get currentEntries =>
      recording ? List.unmodifiable(_entries) : (_unsaved?.entries ?? const []);

  /// Permintaan valid yang dibuang sejak batas [maxEntries] tercapai.
  int get droppedCount => _dropped;

  /// Hasil perekaman terakhir yang sudah dihentikan tetapi belum berhasil
  /// disimpan ke berkas. Ditahan supaya data tidak hilang bila penyimpanan
  /// gagal; null setelah [markSaved], [discard], atau [start].
  HarCaptureData? get unsavedCapture => _unsaved;

  void markSaved() {
    if (_unsaved == null) return;
    _unsaved = null;
    notifyListeners();
  }

  String _script(String template) =>
      template.replaceFirst('__SLOT__', _slot).replaceFirst('__TOKEN__', _token);

  /// Skrip pemasang hook untuk dipakai sebagai UserScript AT_DOCUMENT_START
  /// (semua frame). Kosong bila perekaman belum dimulai. Idempoten: aman
  /// dijalankan lagi lewat [reinstall].
  String get installScript => recording ? _script(_install) : '';

  static String _newToken() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> start(RunJs run, {String? url, String? title}) async {
    if (recording) return;
    _token = _newToken();
    _slot = '_${_newToken().substring(0, 16)}';
    _unsaved = null;
    _entries.clear();
    _paired.clear();
    _bodyBytes = 0;
    _dropped = 0;
    paused = false;
    ignoredWhilePaused = 0;
    startedAt = DateTime.now().toUtc();
    _pages.clear();
    _openPage(url ?? '', title);
    recording = true;
    notifyListeners();
    try {
      await run(_script(_install));
    } catch (e) {
      recording = false;
      _entries.clear();
      _pages.clear();
      notifyListeners();
      throw StateError('Pemasangan perekam HAR gagal: $e');
    }
  }

  void _openPage(String url, String? title) {
    final uri = Uri.tryParse(url);
    final clean = uri != null && _okScheme(uri) ? _sanitizeUrl(uri) : '';
    _pages.add(_Page('wrt-page-${_pages.length + 1}', DateTime.now().toUtc(), clean,
        (title != null && title.isNotEmpty) ? title : (clean.isEmpty ? 'WRT Web capture' : clean)));
  }

  /// Navigasi baru di frame utama: membuka "page" HAR baru. Panggilan ganda
  /// untuk URL sama dalam 500 ms (event beruntun) tidak membuat page baru.
  void navigated(String url) {
    if (!recording) return;
    final uri = Uri.tryParse(url);
    final clean = uri != null && _okScheme(uri) ? _sanitizeUrl(uri) : '';
    final last = _pages.isEmpty ? null : _pages.last;
    if (last != null &&
        last.url == clean &&
        DateTime.now().toUtc().difference(last.at) < const Duration(milliseconds: 500)) {
      return;
    }
    _openPage(url, null);
  }

  /// Halaman selesai dimuat: isi judul dan `pageTimings.onLoad` page terakhir.
  void pageLoaded({String? title}) {
    if (!recording || _pages.isEmpty) return;
    final p = _pages.last;
    if (title != null && title.isNotEmpty) p.title = title;
    p.onLoad = DateTime.now().toUtc().difference(p.at).inMilliseconds.toDouble();
  }

  Future<void> reinstall(RunJs run) async {
    if (!recording) return;
    try {
      await run(_script(_install));
    } catch (_) {}
  }

  void pause() {
    if (!recording || paused) return;
    paused = true;
    notifyListeners();
  }

  void resume() {
    if (!recording || !paused) return;
    paused = false;
    notifyListeners();
  }

  /// Menghapus semua entri yang sudah tercatat tanpa menghentikan perekaman.
  /// Page dimulai ulang dari halaman yang sedang terbuka.
  void clearEntries() {
    if (!recording) return;
    _entries.clear();
    _paired.clear();
    _bodyBytes = 0;
    _dropped = 0;
    ignoredWhilePaused = 0;
    final last = _pages.isEmpty ? null : _pages.last;
    _pages.clear();
    if (last != null) {
      final p = _Page('wrt-page-1', DateTime.now().toUtc(), last.url, last.title);
      _pages.add(p);
    }
    notifyListeners();
  }

  bool _ignoredPaused() {
    if (!paused) return false;
    ignoredWhilePaused++;
    return true;
  }

  bool _reserve() {
    if (_entries.length < maxEntries) return true;
    // Penuh: catat jumlahnya supaya pengguna tahu ada yang terlewat.
    // Beritahu pendengar sekali saja (saat pertama kali penuh).
    _dropped++;
    if (_dropped == 1) notifyListeners();
    return false;
  }

  static bool _okScheme(Uri uri) =>
      uri.scheme == 'http' || uri.scheme == 'https' || uri.scheme == 'ws' || uri.scheme == 'wss';

  void onMessage(String raw) {
    if (!recording) return;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return;
    }
    if (decoded is! Map || decoded['t'] != _token) return;
    final msgKind = decoded['kind'];
    if (msgKind != 'entry' && msgKind != 'res') return;
    if (_ignoredPaused()) return;
    final data = decoded['data'];
    if (data is! Map || data['u'] is! String || (data['u'] as String).length > 8192) return;
    if (msgKind == 'res') {
      _onResourceTiming(data);
      return;
    }
    final uri = Uri.tryParse(data['u'] as String);
    if (uri == null || !_okScheme(uri)) return;
    if (!_reserve()) return;
    final url = _sanitizeUrl(uri);
    final started = DateTime.tryParse('${data['ts']}')?.toUtc() ?? DateTime.now().toUtc();
    final duration = data['ms'] is num ? (data['ms'] as num).toDouble().clamp(0, 86400000) : 0.0;
    final status = data['s'] is num ? (data['s'] as num).toInt().clamp(0, 999) : 0;
    final mime = _safeMime(data['ct']);
    final kind = data['k'] is String ? data['k'] as String : '';
    final httpVersion = _httpVersion(data['hv']);
    final entry = <String, dynamic>{
      'startedDateTime': started.toIso8601String(),
      'time': duration,
      'request': <String, dynamic>{
        'method': _safeMethod(data['m']),
        'url': url,
        'httpVersion': httpVersion,
        'cookies': <Object>[],
        'headers': _safeHeaders(data['qh'], request: true),
        'queryString': _queryEntries(Uri.parse(url)),
        'headersSize': -1,
        'bodySize': -1,
      },
      'response': <String, dynamic>{
        'status': status,
        'statusText': '',
        'httpVersion': httpVersion,
        'cookies': <Object>[],
        'headers': _safeHeaders(data['rh']),
        'content': <String, dynamic>{'size': 0, 'mimeType': mime},
        'redirectURL': '',
        'headersSize': -1,
        'bodySize': -1,
      },
      'cache': <String, dynamic>{},
      'timings': _timings(data['tm'], duration.toDouble()),
    };
    final type = _kindType[kind];
    if (type != null) entry['_resourceType'] = type;
    _applyRequestBody(entry['request'] as Map<String, dynamic>, data);
    final response = entry['response'] as Map<String, dynamic>;
    switch (kind) {
      case 'ws':
        _applyWebSocket(entry, data);
      case 'beacon':
        (response['content'] as Map<String, dynamic>)['comment'] =
            'sendBeacon: respons tidak bisa dibaca; status 0 = tidak diketahui '
            '(${data['ok'] == true ? 'diterima antrean browser' : 'ditolak browser'})';
      case 'doc':
        _applyContent(response, data, mime, documentKind: true);
      default:
        _applyContent(response, data, mime);
    }
    _addScriptEntry(entry, kind);
    notifyListeners();
  }

  /// Entri dari PerformanceObserver (Resource Timing) untuk gambar, CSS, JS,
  /// font, dan media yang tidak lewat hook. Lebih lengkap daripada
  /// onLoadResource: ukuran, versi HTTP, rincian waktu, dan status bila WebView
  /// menyediakannya. Header dan isi tetap tidak tersedia.
  void _onResourceTiming(Map data) {
    final uri = Uri.tryParse('${data['u']}');
    if (uri == null || !_okScheme(uri)) return;
    final url = _sanitizeUrl(uri);
    final at = DateTime.tryParse('${data['ts']}')?.toUtc() ?? DateTime.now().toUtc();
    final duration = data['ms'] is num
        ? (data['ms'] as num).toDouble().clamp(0.0, 86400000.0).toDouble()
        : 0.0;
    final status = data['s'] is num ? (data['s'] as num).toInt().clamp(0, 999).toInt() : 0;
    final initiator = data['ti'] is String ? (data['ti'] as String).toLowerCase() : '';
    final type = _resourceTypeFor(initiator, uri);
    final proto = _httpVersion(data['hv']);
    final encoded = _sizeOf(data['rl']);
    final decoded = _sizeOf(data['dl']);
    final transfer = _sizeOf(data['xs']);
    final entry = <String, dynamic>{
      'startedDateTime': at.toIso8601String(),
      'time': duration,
      'request': <String, dynamic>{
        'method': 'GET',
        'url': url,
        'httpVersion': proto,
        'cookies': <Object>[],
        'headers': <Object>[],
        'queryString': _queryEntries(Uri.parse(url)),
        'headersSize': -1,
        'bodySize': -1,
      },
      'response': <String, dynamic>{
        'status': status,
        'statusText': '',
        'httpVersion': proto,
        'cookies': <Object>[],
        'headers': <Object>[],
        'content': <String, dynamic>{
          'size': decoded >= 0 ? decoded : 0,
          'mimeType': _guessMime(uri, type),
          'comment': status > 0
              ? 'status dari Resource Timing; header dan isi tidak tersedia'
              : 'status, header, dan isi tidak tersedia (Resource Timing hanya '
                  'memberi URL, waktu, dan ukuran); mimeType hanya tebakan dari ekstensi',
        },
        'redirectURL': '',
        'headersSize': -1,
        'bodySize': encoded,
      },
      'cache': <String, dynamic>{},
      'timings': _timings(data['tm'], duration),
      '_resourceType': type,
      '_wrtSource': 'resourceTiming',
      '_initiatorType': initiator,
      if (transfer >= 0) '_transferSize': transfer,
    };
    // Gantikan placeholder onLoadResource yang sudah ada untuk resource ini.
    if (_replacePlaceholder(entry, _dedupeKey(url), at)) {
      notifyListeners();
      return;
    }
    if (!_reserve()) return;
    _entries.add(entry);
    notifyListeners();
  }

  static int _sizeOf(Object? v) => v is num && v >= 0 ? v.toInt() : -1;

  /// Ganti placeholder onLoadResource yang belum dipasangkan dengan entri
  /// Resource Timing ini (jumlah entri tidak berubah).
  bool _replacePlaceholder(Map<String, dynamic> entry, String key, DateTime at) {
    final from = _entries.length > 100 ? _entries.length - 100 : 0;
    for (var i = _entries.length - 1; i >= from; i--) {
      final e = _entries[i];
      if (e['_wrtSource'] != 'onLoadResource' || _paired.contains(e)) continue;
      if (_dedupeKey((e['request'] as Map)['url'] as String) != key) continue;
      final t = DateTime.tryParse(e['startedDateTime'] as String);
      if (t == null || t.difference(at).abs() > _pairWindow) continue;
      _entries[i] = entry;
      return true;
    }
    return false;
  }

  /// Cocokkan satu lawan satu dengan entri Resource Timing yang belum dipasangkan.
  bool _pairResourceTiming(String clean, DateTime at) {
    final key = _dedupeKey(clean);
    final from = _entries.length > 100 ? _entries.length - 100 : 0;
    for (var i = _entries.length - 1; i >= from; i--) {
      final e = _entries[i];
      if (e['_wrtSource'] != 'resourceTiming' || _paired.contains(e)) continue;
      if (_dedupeKey((e['request'] as Map)['url'] as String) != key) continue;
      final t = DateTime.tryParse(e['startedDateTime'] as String);
      if (t == null || t.difference(at).abs() > _pairWindow) continue;
      _paired.add(e);
      return true;
    }
    return false;
  }

  static String _httpVersion(Object? v) {
    switch ('$v'.toLowerCase()) {
      case 'h3':
      case 'h3-29':
        return 'HTTP/3.0';
      case 'h2':
        return 'HTTP/2.0';
      case 'http/1.1':
        return 'HTTP/1.1';
      case 'http/1.0':
        return 'HTTP/1.0';
    }
    return '';
  }

  /// Rincian waktu dari Resource/Navigation Timing bila ada (`tm`); bila
  /// tidak (lintas-origin tanpa Timing-Allow-Origin, dsb.) hanya `wait` =
  /// total durasi, dan bidang lain -1 (tidak tersedia).
  static Map<String, dynamic> _timings(Object? tm, double total) {
    double f(Object? v, double dflt) =>
        v is num ? v.toDouble().clamp(-1.0, 86400000.0).toDouble() : dflt;
    if (tm is! Map) {
      return <String, dynamic>{'send': -1, 'wait': total, 'receive': 0};
    }
    return <String, dynamic>{
      'blocked': f(tm['blocked'], -1),
      'dns': f(tm['dns'], -1),
      'connect': f(tm['connect'], -1),
      'ssl': f(tm['ssl'], -1),
      'send': -1,
      'wait': f(tm['wait'], total),
      'receive': f(tm['receive'], 0),
    };
  }

  static const _kindType = {'doc': 'document', 'ws': 'websocket', 'beacon': 'ping'};

  // ---- Pasangan entri skrip <-> onLoadResource ----

  // Jenis initiator yang juga ditangkap hook skrip; hanya ini yang dicocokkan.
  static const _pairedInitiators = {'fetch', 'xmlhttprequest', 'beacon', 'iframe', 'frame'};

  static String _dedupeKey(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return url;
    return '${u.scheme}://${u.host}:${u.port}${u.path.isEmpty ? '/' : u.path}?${u.query}';
  }

  static const _pairWindow = Duration(seconds: 3);

  /// Entri dari hook skrip: bila `onLoadResource` sudah mencatat permintaan
  /// yang sama (placeholder tanpa status), placeholder diganti entri yang
  /// lebih lengkap ini.
  void _addScriptEntry(Map<String, dynamic> entry, String kind) {
    final req = entry['request'] as Map<String, dynamic>;
    final key = _dedupeKey(req['url'] as String);
    final at = DateTime.tryParse(entry['startedDateTime'] as String) ?? DateTime.now().toUtc();
    final from = _entries.length > 100 ? _entries.length - 100 : 0;
    for (var i = _entries.length - 1; i >= from; i--) {
      final e = _entries[i];
      if (e['_wrtSource'] != 'onLoadResource' || _paired.contains(e)) continue;
      if (_dedupeKey((e['request'] as Map)['url'] as String) != key) continue;
      final t = DateTime.tryParse(e['startedDateTime'] as String);
      if (t == null || t.difference(at).abs() > _pairWindow) continue;
      _entries.removeAt(i);
      break;
    }
    _entries.add(entry);
  }

  /// Dipanggil dari `onLoadResource` WebView untuk resource yang tidak lewat
  /// hook skrip: gambar, CSS, JS, font, media, iframe. `onLoadResource` hanya
  /// memberi URL, jenis initiator, dan durasi: status, header, dan isi TIDAK
  /// tersedia sehingga entri ditandai `_wrtSource: onLoadResource`.
  void addResource({required String url, String? initiatorType, double? durationMs}) {
    if (!recording || url.length > 8192) return;
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
    if (_ignoredPaused()) return;
    final dur = (durationMs ?? 0).clamp(0, 86400000).toDouble();
    final now = DateTime.now().toUtc();
    final started = now.subtract(Duration(microseconds: (dur * 1000).round()));
    final clean = _sanitizeUrl(uri);
    final init = (initiatorType ?? '').toLowerCase();
    if (_pairedInitiators.contains(init)) {
      final key = _dedupeKey(clean);
      final from = _entries.length > 100 ? _entries.length - 100 : 0;
      for (var i = _entries.length - 1; i >= from; i--) {
        final e = _entries[i];
        if (e['_wrtSource'] == 'onLoadResource' || _paired.contains(e)) continue;
        if (_dedupeKey((e['request'] as Map)['url'] as String) != key) continue;
        final t = DateTime.tryParse(e['startedDateTime'] as String);
        if (t == null || t.difference(started).abs() > _pairWindow) continue;
        _paired.add(e);
        return; // sudah tercatat lengkap oleh hook skrip
      }
    } else if (_pairResourceTiming(clean, started)) {
      return; // sudah tercatat oleh Resource Timing (lebih lengkap)
    }
    if (!_reserve()) return;
    final type = _resourceTypeFor(init, uri);
    _entries.add(<String, dynamic>{
      'startedDateTime': started.toIso8601String(),
      'time': dur,
      'request': <String, dynamic>{
        'method': 'GET',
        'url': clean,
        'httpVersion': '',
        'cookies': <Object>[],
        'headers': <Object>[],
        'queryString': _queryEntries(Uri.parse(clean)),
        'headersSize': -1,
        'bodySize': -1,
      },
      'response': <String, dynamic>{
        'status': 0,
        'statusText': '',
        'httpVersion': '',
        'cookies': <Object>[],
        'headers': <Object>[],
        'content': <String, dynamic>{
          'size': 0,
          'mimeType': _guessMime(uri, type),
          'comment': 'status, header, dan isi tidak tersedia dari onLoadResource; '
              'mimeType hanya tebakan dari ekstensi',
        },
        'redirectURL': '',
        'headersSize': -1,
        'bodySize': -1,
      },
      'cache': <String, dynamic>{},
      'timings': <String, dynamic>{'send': -1, 'wait': dur, 'receive': 0},
      '_resourceType': type,
      '_wrtSource': 'onLoadResource',
    });
    notifyListeners();
  }

  static String _ext(Uri uri) {
    final seg = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
    final dot = seg.lastIndexOf('.');
    return dot < 0 ? '' : seg.substring(dot + 1).toLowerCase();
  }

  static const _imgExt = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'avif', 'svg', 'ico', 'bmp'};
  static const _fontExt = {'woff', 'woff2', 'ttf', 'otf', 'eot'};
  static const _mediaExt = {'mp4', 'webm', 'mp3', 'ogg', 'm4a', 'wav', 'm3u8', 'ts'};

  @visibleForTesting
  static String resourceTypeFor(String initiator, Uri uri) => _resourceTypeFor(initiator, uri);

  static String _resourceTypeFor(String initiator, Uri uri) {
    final ext = _ext(uri);
    switch (initiator) {
      case 'img':
      case 'image':
        return 'image';
      case 'script':
        return 'script';
      case 'iframe':
      case 'frame':
        return 'document';
      case 'video':
      case 'audio':
        return 'media';
      case 'fetch':
        return 'fetch';
      case 'xmlhttprequest':
        return 'xhr';
      case 'beacon':
        return 'ping';
    }
    if (ext == 'css') return 'stylesheet';
    if (_fontExt.contains(ext)) return 'font';
    if (_imgExt.contains(ext)) return 'image';
    if (_mediaExt.contains(ext)) return 'media';
    if (ext == 'js' || ext == 'mjs') return 'script';
    return 'other';
  }

  static String _guessMime(Uri uri, String type) {
    switch (_ext(uri)) {
      case 'css': return 'text/css';
      case 'js':
      case 'mjs': return 'application/javascript';
      case 'json': return 'application/json';
      case 'html':
      case 'htm': return 'text/html';
      case 'png': return 'image/png';
      case 'jpg':
      case 'jpeg': return 'image/jpeg';
      case 'gif': return 'image/gif';
      case 'webp': return 'image/webp';
      case 'avif': return 'image/avif';
      case 'svg': return 'image/svg+xml';
      case 'ico': return 'image/x-icon';
      case 'woff': return 'font/woff';
      case 'woff2': return 'font/woff2';
      case 'ttf': return 'font/ttf';
      case 'otf': return 'font/otf';
      case 'mp4': return 'video/mp4';
      case 'webm': return 'video/webm';
      case 'mp3': return 'audio/mpeg';
    }
    return type == 'document' ? 'text/html' : 'application/octet-stream';
  }

  // ---- Isi request ----

  static String _headerValue(Object? headers, String name) {
    if (headers is! List) return '';
    for (final h in headers) {
      if (h is Map && '${h['name']}'.toLowerCase() == name) return '${h['value']}';
    }
    return '';
  }

  static String _skipReason(Object? why, [Object? size]) {
    final n = size is num && size >= 0 ? ' (${size.toInt()} byte)' : '';
    switch (why) {
      case 'cut':
        return 'dipotong: lebih dari ${_maxSingleBody ~/ 1024} KB$n, isi tidak disimpan';
      case 'blob':
        return 'dilewati: Blob/biner tidak disimpan$n';
      case 'binary':
        return 'dilewati: data biner tidak disimpan$n';
      case 'stream':
        return 'dilewati: ReadableStream tidak bisa dibaca';
      case 'request':
        return 'dilewati: isi dari objek Request tidak dibaca';
      case 'nonjson':
        return 'dilewati: bukan JSON atau form, isi tidak disimpan$n';
      case 'budget':
        return 'dilewati: batas total isi HAR tercapai$n';
      case 'bad-json':
        return 'dilewati: JSON tidak valid$n';
      case 'err':
        return 'dilewati: gagal membaca isi';
      case 'timeout':
        return 'dilewati: respons belum selesai dalam 10 detik (mis. aliran), isi tidak disimpan';
    }
    if (why is String && why.startsWith('type:')) {
      return 'dilewati: responseType ${why.substring(5)} tidak dibaca';
    }
    return 'dilewati: tipe isi tidak dikenali$n';
  }

  static const _rewritten = 'format ditulis ulang karena ada nilai yang disamarkan';

  /// True bila [bytes] muat di sisa anggaran isi; sekaligus memakainya.
  bool _spend(int bytes) {
    if (_bodyBytes + bytes > maxBodyBytes) return false;
    _bodyBytes += bytes;
    return true;
  }

  /// Teks JSON yang sudah disamarkan. Teks asli dipertahankan apa adanya bila
  /// tidak ada yang disamarkan; bila ada, ditulis ulang dan diberi keterangan.
  /// Null bila [text] bukan JSON.
  static ({String text, bool rewritten})? _redactedJsonText(String text) {
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      return null;
    }
    final redacted = SecretRedactor.redactJson(decoded);
    final out = jsonEncode(redacted);
    if (out == jsonEncode(decoded)) return (text: text, rewritten: false);
    return (text: out, rewritten: true);
  }

  /// Tipe isi yang disimpan sebagai teks: JSON, XML, JS, CSS, form, CSV, dan
  /// teks biasa. HTML (dokumen, sudah ada di perekam halaman) dan aliran
  /// text/event-stream tidak disimpan.
  static bool isTextType(String mime) {
    final m = mime.toLowerCase();
    if (m.contains('event-stream') || m.contains('html')) return false;
    return m.contains('json') ||
        m.contains('xml') ||
        m.contains('javascript') ||
        m.contains('ecmascript') ||
        m.contains('css') ||
        m.startsWith('text/') ||
        m.contains('x-www-form-urlencoded') ||
        m.contains('graphql') ||
        m.contains('csv');
  }

  /// Teks non-JSON yang disamarkan. Selalu ada hasilnya (tidak pernah null).
  static ({String text, bool rewritten}) _redactedPlainText(String text) {
    final out = SecretRedactor.redactText(text);
    return (text: out, rewritten: out != text);
  }

  static List<Map<String, String>> _redactParams(List<Map<String, String>> raw) => [
        for (final p in raw)
          {
            ...p,
            if (p.containsKey('value'))
              'value': SecretRedactor.isSecretKey(p['name']!)
                  ? SecretRedactor.marker
                  : SecretRedactor.redactValue(p['value']!),
          },
      ];

  static List<Map<String, String>> _splitUrlEncoded(String text) {
    final out = <Map<String, String>>[];
    for (final part in text.split('&')) {
      if (part.isEmpty || out.length >= 100) continue;
      final eq = part.indexOf('=');
      String dec(String v) {
        try {
          return Uri.decodeQueryComponent(v);
        } catch (_) {
          return v;
        }
      }
      out.add({
        'name': dec(eq < 0 ? part : part.substring(0, eq)),
        'value': eq < 0 ? '' : dec(part.substring(eq + 1)),
      });
    }
    return out;
  }

  void _applyRequestBody(Map<String, dynamic> request, Map data) {
    final ct = _headerValue(request['headers'], 'content-type');
    Map<String, dynamic> skipped(Object? why, Object? size, {String? mime}) {
      request['bodySize'] = size is num && size >= 0 ? size.toInt() : -1;
      return {
        'mimeType': mime ?? (ct.isEmpty ? 'application/octet-stream' : ct),
        'text': '',
        'comment': _skipReason(why, size),
      };
    }

    final qs = data['qs'];
    if (qs is Map) {
      request['postData'] = skipped(qs['why'], qs['n']);
      return;
    }
    final qp = data['qp'];
    if (qp is List) {
      final params = <Map<String, String>>[];
      for (final p in qp.take(100)) {
        if (p is! Map || p['name'] is! String) continue;
        final name = p['name'] as String;
        if (p['value'] is String) {
          params.add({'name': name, 'value': p['value'] as String});
        } else {
          params.add({
            'name': name,
            'fileName': '${p['fileName'] ?? ''}',
            'contentType': '${p['contentType'] ?? ''}',
            'comment': 'berkas: isi tidak disimpan'
                '${p['size'] is num ? ' (${(p['size'] as num).toInt()} byte)' : ''}',
          });
        }
      }
      final post = <String, dynamic>{
        'mimeType': ct.isEmpty ? 'multipart/form-data' : ct,
        'params': _redactParams(params),
      };
      final bytes = utf8.encode(jsonEncode(post)).length;
      if (_spend(bytes)) {
        request['postData'] = post;
        request['bodySize'] = bytes;
      } else {
        request['postData'] = skipped('budget', bytes, mime: post['mimeType'] as String);
      }
      return;
    }
    final qb = data['qb'];
    if (qb is! String || qb.isEmpty) return;
    if (qb.length > _maxSingleBody) {
      request['postData'] = skipped('cut', qb.length);
      return;
    }
    final wire = utf8.encode(qb).length;
    final js = _redactedJsonText(qb);
    Map<String, dynamic> post;
    if (js != null) {
      post = {
        'mimeType': ct.isEmpty ? 'application/json' : ct,
        'text': js.text,
        if (js.rewritten) 'comment': _rewritten,
      };
    } else if (data['qf'] == 'urlencoded' || ct.toLowerCase().contains('x-www-form-urlencoded')) {
      post = {
        'mimeType': ct.isEmpty ? 'application/x-www-form-urlencoded' : ct,
        'params': _redactParams(_splitUrlEncoded(qb)),
      };
    } else if (ct.isNotEmpty && isTextType(ct)) {
      // Teks biasa (text/plain, XML, CSV, ...) dengan tipe yang jelas.
      final plain = _redactedPlainText(qb);
      post = {
        'mimeType': ct,
        'text': plain.text,
        if (plain.rewritten) 'comment': _rewritten,
      };
    } else {
      request['postData'] = skipped('nonjson', wire);
      return;
    }
    final bytes = utf8.encode(jsonEncode(post)).length;
    if (!_spend(bytes)) {
      request['postData'] = skipped('budget', wire, mime: post['mimeType'] as String);
      return;
    }
    request['postData'] = post;
    request['bodySize'] = wire;
  }

  // ---- Isi response ----

  void _applyContent(Map<String, dynamic> response, Map data, String mime,
      {bool documentKind = false}) {
    final content = response['content'] as Map<String, dynamic>;
    final rl = data['rl'] is num ? (data['rl'] as num).toInt() : -1;
    if (rl >= 0) {
      content['size'] = rl;
      response['bodySize'] = rl;
    }
    if (documentKind) {
      content['comment'] = 'dilewati: isi dokumen tidak disimpan (lihat perekam halaman)';
      return;
    }
    final rc = data['rc'];
    final rb = data['rb'];
    final isJson = mime.toLowerCase().contains('json');
    String? why;
    if (!isTextType(mime)) {
      content['comment'] = 'dilewati: bukan JSON atau teks yang didukung ($mime), isi tidak disimpan';
      return;
    }
    if (rc != null) {
      why = rc is String ? rc : 'err';
    } else if (rb is! String) {
      why = 'err';
    } else if (rb.length > _maxSingleBody) {
      why = 'cut';
    } else {
      final js = isJson ? _redactedJsonText(rb) : _redactedPlainText(rb);
      if (js == null) {
        why = 'bad-json';
      } else {
        final bytes = utf8.encode(js.text).length;
        if (!_spend(bytes)) {
          why = 'budget';
        } else {
          content['text'] = js.text;
          if (rl < 0) {
            content['size'] = utf8.encode(rb).length;
            response['bodySize'] = content['size'];
          }
          if (js.rewritten) content['comment'] = _rewritten;
          return;
        }
      }
    }
    content['comment'] = _skipReason(why, rl >= 0 ? rl : null);
  }

  // ---- WebSocket ----

  void _applyWebSocket(Map<String, dynamic> entry, Map data) {
    final response = entry['response'] as Map<String, dynamic>;
    final content = response['content'] as Map<String, dynamic>;
    content['comment'] = 'WebSocket: ${response['status'] == 101 ? 'tersambung' : 'tidak tersambung'}; '
        'pesan di _webSocketMessages (hanya JSON, disamarkan; biner/non-JSON hanya ukuran)';
    final wn = data['wn'];
    if (wn is Map) {
      entry['_wrtWebSocket'] = {
        'sent': wn['sent'] is num ? (wn['sent'] as num).toInt() : 0,
        'received': wn['recv'] is num ? (wn['recv'] as num).toInt() : 0,
        if (wn['cut'] == true) 'comment': 'dipotong: hanya 100 pesan pertama yang dirinci',
      };
    }
    final wm = data['wm'];
    if (wm is! List) return;
    final out = <Map<String, dynamic>>[];
    for (final m in wm.take(100)) {
      if (m is! Map) continue;
      final type = m['type'] == 'send' ? 'send' : 'receive';
      final len = m['len'] is num ? (m['len'] as num).toInt() : -1;
      var text = '';
      String? note;
      final d = m['data'];
      if (d is String) {
        final js = d.length <= 2048 ? _redactedJsonText(d) : null;
        if (js == null) {
          note = d.length > 2048
              ? 'dipotong: pesan lebih dari 2 KB, isi tidak disimpan'
              : 'dilewati: bukan JSON, isi tidak disimpan';
        } else if (_spend(utf8.encode(js.text).length)) {
          text = js.text;
          if (js.rewritten) note = _rewritten;
        } else {
          note = 'dilewati: batas total isi HAR tercapai';
        }
      } else {
        note = 'dilewati: pesan biner, isi tidak disimpan';
      }
      out.add({
        'type': type,
        'time': m['time'] is num ? (m['time'] as num).toDouble() : 0.0,
        'opcode': m['opcode'] == 2 ? 2 : 1,
        'data': text,
        '_length': len,
        if (note != null) '_wrtNote': note,
      });
    }
    entry['_webSocketMessages'] = out;
  }

  HarCaptureData stop() {
    if (!recording) throw StateError('Perekaman HAR tidak aktif.');
    final ended = DateTime.now().toUtc();
    // Caller awaits uninstall before calling stop; keep this sync to make the
    // immutable capture snapshot deterministic.
    recording = false;
    paused = false;
    final pages = [
      for (final p in _pages)
        <String, dynamic>{
          'startedDateTime': p.at.toIso8601String(),
          'id': p.id,
          'title': p.title,
          'pageTimings': <String, dynamic>{'onContentLoad': -1, 'onLoad': p.onLoad},
          if (p.url.isNotEmpty) '_url': p.url,
        },
    ];
    String refFor(DateTime t) {
      var id = _pages.isEmpty ? 'wrt-page-1' : _pages.first.id;
      for (final p in _pages) {
        if (p.at.isAfter(t)) break;
        id = p.id;
      }
      return id;
    }

    final data = HarCaptureData(
      startedAt: startedAt ?? ended,
      endedAt: ended,
      entries: List.unmodifiable(_entries.map((e) {
        final copy = Map<String, dynamic>.from(e);
        final t = DateTime.tryParse('${e['startedDateTime']}') ?? ended;
        copy['pageref'] = refFor(t);
        return copy;
      })),
      dropped: _dropped,
      pages: List.unmodifiable(pages),
    );
    // Simpan salinan sampai pemanggil memastikan berkas tertulis (markSaved).
    _unsaved = data;
    _entries.clear();
    _pages.clear();
    _paired.clear();
    _bodyBytes = 0;
    _dropped = 0;
    notifyListeners();
    return data;
  }

  Future<void> uninstall(RunJs run) async {
    try {
      await run(_script(_uninstall));
    } catch (_) {}
  }

  void discard() {
    recording = false;
    paused = false;
    ignoredWhilePaused = 0;
    _unsaved = null;
    _entries.clear();
    _pages.clear();
    _paired.clear();
    _bodyBytes = 0;
    _dropped = 0;
    notifyListeners();
  }

  @visibleForTesting
  static String sanitizeUrl(Uri uri) => _sanitizeUrl(uri);

  /// Membuang userinfo dan fragment, lalu menyamarkan rahasia di query
  /// (berdasarkan nama key dan bentuk nilai) dan di path (segmen bertoken,
  /// tautan reset/undangan, parameter matriks `;jsessionid=`). Query yang
  /// tidak berubah tidak ditulis ulang supaya encoding aslinya terjaga.
  static String _sanitizeUrl(Uri uri) {
    var u = uri.replace(userInfo: '', fragment: '');
    try {
      final segs = SecretRedactor.redactPathSegments(u.pathSegments);
      if (segs != null) u = u.replace(pathSegments: segs);
    } catch (_) {}
    if (u.hasQuery) {
      try {
        var changed = false;
        final q = <String, List<String>>{};
        for (final e in u.queryParametersAll.entries) {
          final secretKey = SecretRedactor.isSecretKey(e.key);
          q[e.key] = [
            for (final v in e.value)
              () {
                final r = secretKey ? SecretRedactor.marker : SecretRedactor.redactValue(v);
                if (r != v) changed = true;
                return r;
              }(),
          ];
        }
        if (changed) u = u.replace(queryParameters: q);
      } catch (_) {
        // Query rusak (encoding % tidak valid): buang daripada bocor.
        u = u.replace(query: '');
      }
    }
    final sanitized = u.toString();
    return sanitized.endsWith('#') ? sanitized.substring(0, sanitized.length - 1) : sanitized;
  }

  static List<Map<String, String>> _queryEntries(Uri uri) => uri.queryParameters.entries
      .map((e) => {'name': e.key, 'value': e.value})
      .toList(growable: false);

  static String _safeMethod(Object? value) {
    final s = '$value'.toUpperCase();
    return RegExp(r'^[A-Z]{1,16}$').hasMatch(s) ? s : 'GET';
  }

  static String _safeMime(Object? value) {
    if (value is! String) return 'application/octet-stream';
    final mime = value.split(';').first.trim();
    return mime.length <= 120 ? mime : 'application/octet-stream';
  }

  static List<Map<String, String>> _safeHeaders(Object? raw, {bool request = false}) {
    const respAllow = {
      'content-type', 'content-length', 'content-encoding', 'cache-control',
      'date', 'etag', 'last-modified', 'expires', 'vary',
    };
    // Header request yang tidak membawa kredensial; accept/accept-language
    // ikut karena skrip JS sudah mengumpulkannya.
    const reqAllow = {
      'content-type', 'content-length', 'content-encoding', 'cache-control',
      'accept', 'accept-language',
    };
    final allow = request ? reqAllow : respAllow;
    if (raw is! List) return const [];
    final out = <Map<String, String>>[];
    for (final h in raw) {
      if (h is! Map || h['name'] is! String || h['value'] is! String) continue;
      final name = (h['name'] as String).toLowerCase();
      final value = h['value'] as String;
      if (out.length < 32 && allow.contains(name) && value.length <= 512) {
        out.add({'name': name, 'value': value});
      }
    }
    return out;
  }

  @visibleForTesting
  static Map<String, dynamic> document(HarCaptureData capture, {String appVersion = ''}) => {
        'log': {
          'version': '1.2',
          'creator': {'name': 'WRT', 'version': appVersion.isEmpty ? 'unknown' : appVersion},
          'comment': 'WRT HAR observes what the WebView exposes to page JavaScript: fetch/XHR, sendBeacon, WebSocket, document navigations, and images/CSS/JS/fonts/media/iframes via Resource Timing (URL, timings, size, HTTP version; status when the browser reports it). Entries tagged _wrtSource=onLoadResource only have URL and duration; _wrtSource=resourceTiming has no headers or body. Bodies are kept for JSON, other structured text (XML, JS, CSS, form, CSV, text/plain) up to a size cap; skipped or truncated bodies carry a comment. Secrets are redacted by key name (token/password/cookie/apiKey/sessionId..., not counters like sessionCount) and by value shape (JWT, Bearer/Basic, known API-key prefixes, long random strings) in query, URL path, JSON, form fields and WebSocket JSON; markers: [redacted], [redacted:jwt], [redacted:token].',
          'pages': capture.pages.isNotEmpty
              ? capture.pages
              : [
                  {
                    'startedDateTime': capture.startedAt.toIso8601String(),
                    'id': 'wrt-page-1',
                    'title': 'WRT Web capture',
                    'pageTimings': {'onContentLoad': -1, 'onLoad': -1},
                  }
                ],
          'entries': capture.entries,
          if (capture.dropped > 0) '_wrtDroppedEntries': capture.dropped,
        }
      };

  static String toHarJson(HarCaptureData capture, {String appVersion = ''}) =>
      const JsonEncoder.withIndent('  ').convert(document(capture, appVersion: appVersion));

  /// Seperti [toHarJson], tetapi menulis JSON di isolate lain supaya rekaman
  /// besar (ribuan entri dengan isi) tidak membekukan layar. Bila isolate tidak
  /// bisa dipakai, jatuh kembali ke penulisan biasa.
  static Future<String> toHarJsonAsync(HarCaptureData capture, {String appVersion = ''}) async {
    try {
      return await compute(_encodeHar, <String, Object>{'capture': capture, 'version': appVersion});
    } catch (_) {
      return toHarJson(capture, appVersion: appVersion);
    }
  }

  static String _encodeHar(Map<String, Object> args) =>
      toHarJson(args['capture']! as HarCaptureData, appVersion: args['version']! as String);

  // Catatan desain skrip:
  // * Dipasang sebagai UserScript AT_DOCUMENT_START di semua frame (lihat
  //   [installScript]); onLoadStart/onLoadStop hanya cadangan (idempoten).
  // * Token hanya hidup di closure; tidak ada properti window yang memuatnya.
  // * callHandler asli ditangkap saat pemasangan, jadi halaman yang menimpa
  //   window.flutter_inappwebview.callHandler sesudahnya tidak melihat pesan.
  // * Fungsi asli disimpan di properti window acak (__SLOT__) yang tidak
  //   enumerable, bukan di nama tetap seperti __wrtHar*.
  // * Pembungkus dibuat dengan method shorthand (tanpa .prototype), name/length
  //   disamakan dengan aslinya, dan Function.prototype.toString dipantulkan ke
  //   fungsi asli sehingga tampak "[native code]". Ini mempersulit deteksi
  //   tetapi bukan jaminan tak terdeteksi.
  // * Header diterima dalam bentuk Headers, array pasangan, objek biasa, dan
  //   fetch(Request).
  // * Isi respons JSON dibaca lewat stream dengan batas CAP (dan dilewati bila
  //   content-length sudah melebihi CAP), bukan clone().text() penuh.
  // * Kode pendek di pesan: k=jenis (doc/ws/beacon, kosong=fetch/XHR),
  //   qb=isi teks, qf=urlencoded, qp=param FormData, qs={why,n}=isi dilewati,
  //   rb=isi respons, rl=panjang respons, rc=alasan isi respons tak disimpan.
  static const _install = r'''(function(token){
    var SLOT='__SLOT__',w=window,old=null;
    try{old=Object.getOwnPropertyDescriptor(w,SLOT);}catch(e){}
    if(old&&old.value&&old.value.on)return;
    var CAP=65536,FCAP=2048,MSG=100,jstr=JSON.stringify;
    var HDR=/^(content-type|content-length|content-encoding|cache-control|date|etag|last-modified|expires|vary)$/i;
    var QHDR=/^(content-type|content-length|content-encoding|cache-control|accept|accept-language)$/i;
    var P=XMLHttpRequest.prototype,nts=Function.prototype.toString;
    var chObj=null,chFn=null;
    try{chObj=w.flutter_inappwebview;chFn=chObj&&chObj.callHandler;}catch(e){}
    var st={on:true,f:w.fetch,o:P.open,s:P.send,h:P.setRequestHeader,nts:nts,socks:[]};
    var hid=new WeakMap(),xm=new WeakMap(),wsi=new WeakMap();
    function cleanUrl(u){try{var x=new URL(u,location.href);x.hash='';x.username='';x.password='';
      var sensitive=/(token|secret|password|passwd|credential|authorization|auth|apikey|accesskey|sessionid|sessionkey|cookie|signature|privatekey)/i;
      var keys=[];x.searchParams.forEach(function(v,k){keys.push(k);});
      keys.forEach(function(k){if(sensitive.test(k.replace(/[-_.]/g,'')))x.searchParams.set(k,'[redacted]');});
      return x.href;}catch(e){return String(u);}}
    function each(h,cb){try{if(!h)return;if(Array.isArray(h)){h.forEach(function(p){if(p&&p.length>1)cb(p[0],p[1]);});}else if(typeof h.forEach==='function'){h.forEach(function(v,k){cb(k,v);});}else if(typeof h==='object'){Object.keys(h).forEach(function(k){cb(k,h[k]);});}}catch(e){}}
    function pick(h,re){var out=[];each(h,function(k,v){k=String(k);if(out.length<32&&re.test(k))out.push({name:k,value:String(v).slice(0,512)});});return out;}
    function emit(d,kind){try{
      if(!chFn){var c0=w.flutter_inappwebview;if(c0&&c0.callHandler){chObj=c0;chFn=c0.callHandler;}}
      if(chFn)chFn.call(chObj,'WrtHar',jstr({t:token,kind:kind||'entry',data:d}));
    }catch(e){}}
    function fix(fn,orig){try{Object.defineProperty(fn,'name',{value:orig.name,configurable:true});Object.defineProperty(fn,'length',{value:orig.length,configurable:true});hid.set(fn,orig);}catch(e){}return fn;}
    function iso(t){return new Date(t).toISOString();}
    function rnd(x){return Math.round(x*100)/100;}
    // Isi yang dibaca: JSON dan teks terstruktur. HTML dan event-stream tidak.
    function bodyKind(ct){ct=String(ct||'').toLowerCase();if(/event-stream|html/.test(ct))return false;return /json|xml|javascript|ecmascript|css|^text\/|x-www-form-urlencoded|graphql|csv/.test(ct);}
    var BODY_MS=10000;
    // Waktu rinci + versi HTTP dari Resource/Navigation Timing. Lintas-origin
    // tanpa Timing-Allow-Origin: requestStart=0, jadi hanya versi yang diambil.
    function tmOf(e){
      try{
        var out={hv:e.nextHopProtocol||''},rs=e.requestStart;
        if(!(rs>0))return out;
        function seg(a,b){return (a>0||b>0)&&b>a?rnd(b-a):-1;}
        var first=e.domainLookupStart>0?e.domainLookupStart:(e.connectStart>0?e.connectStart:rs);
        out.tm={blocked:Math.max(0,rnd(first-e.startTime)),dns:seg(e.domainLookupStart,e.domainLookupEnd),connect:seg(e.connectStart,e.connectEnd),ssl:e.secureConnectionStart>0?seg(e.secureConnectionStart,e.connectEnd):-1,wait:Math.max(0,rnd(e.responseStart-rs)),receive:Math.max(0,rnd(e.responseEnd-e.responseStart))};
        return out;
      }catch(x){return {};}
    }
    function findRes(raw,start){
      try{
        var abs=new URL(raw,location.href),list;abs.hash='';
        list=performance.getEntriesByName(abs.href,'resource');
        var best=null,bd=1500,base=performance.timeOrigin;
        for(var i=0;i<list.length;i++){var d=Math.abs(base+list[i].startTime-start);if(d<bd){bd=d;best=list[i];}}
        return best;
      }catch(e){return null;}
    }
    // Lengkapi d dengan versi HTTP/waktu rinci lalu kirim. Entri Resource Timing
    // fetch kadang baru ada sesaat sesudah respons: coba lagi sekali.
    function fin(d,raw,start,again){
      var r=findRes(raw,start);
      if(!r&&!again){setTimeout(function(){fin(d,raw,start,true);},100);return;}
      if(r){var p=tmOf(r);if(p.hv)d.hv=p.hv;if(p.tm)d.tm=p.tm;}
      emit(d);
    }
    function describeBody(b){
      try{
        if(b===null||b===undefined)return null;
        if(typeof b==='string')return b.length>CAP?{k:'skip',why:'cut',n:b.length}:{k:'text',s:b};
        if(typeof URLSearchParams==='function'&&b instanceof URLSearchParams){var u=b.toString();return u.length>CAP?{k:'skip',why:'cut',n:u.length}:{k:'text',s:u,f:'urlencoded'};}
        if(typeof FormData==='function'&&b instanceof FormData){var ps=[];b.forEach(function(v,k){if(ps.length>=100)return;if(typeof v==='string')ps.push({name:k,value:v.slice(0,FCAP)});else ps.push({name:k,fileName:(v&&v.name)||'',contentType:(v&&v.type)||'',size:(v&&v.size)});});return {k:'form',p:ps};}
        if(typeof Blob==='function'&&b instanceof Blob)return {k:'skip',why:'blob',n:b.size};
        if(typeof ArrayBuffer==='function'&&(b instanceof ArrayBuffer||ArrayBuffer.isView(b)))return {k:'skip',why:'binary',n:b.byteLength};
        if(typeof ReadableStream==='function'&&b instanceof ReadableStream)return {k:'skip',why:'stream'};
      }catch(e){}
      return {k:'skip',why:'unknown'};
    }
    function setBody(d,bd){
      if(!bd)return;
      if(bd.k==='text'){d.qb=bd.s;if(bd.f)d.qf=bd.f;}
      else if(bd.k==='form')d.qp=bd.p;
      else d.qs={why:bd.why,n:bd.n===undefined?-1:bd.n};
    }
    // Baca isi respons JSON dengan batas CAP tanpa memuat seluruhnya ke memori.
    function readBody(res,cl,done){
      if(cl>CAP){done(null,cl,'cut');return;}
      var c,b=null,rd=null,tm=null,ended=false;
      function end(t,n,why){if(ended)return;ended=true;if(tm)clearTimeout(tm);done(t,n,why);}
      try{c=res.clone();}catch(e){end(null,-1,'err');return;}
      try{b=c.body;}catch(e){}
      // Aliran yang tidak pernah selesai (mis. long-poll) tidak boleh menahan entri.
      tm=setTimeout(function(){try{if(rd)rd.cancel();}catch(e){}end(null,-1,'timeout');},BODY_MS);
      if(b&&typeof b.getReader==='function'&&typeof TextDecoder==='function'){
        rd=b.getReader();
        var dec=new TextDecoder(),txt='',n=0;
        (function pump(){
          rd.read().then(function(r){
            if(ended)return;
            if(r.done){txt+=dec.decode();end(txt,n,null);return;}
            n+=r.value.length;
            if(n>CAP){try{rd.cancel();}catch(e){}end(null,n,'cut');return;}
            txt+=dec.decode(r.value,{stream:true});pump();
          },function(){end(null,n,'err');});
        })();
      }else{
        c.text().then(function(t){if(t.length>CAP)end(null,t.length,'cut');else end(t,t.length,null);},function(){end(null,-1,'err');});
      }
    }
    var M={
      fetch(input,init){
        var f=st.f;
        if(!st.on)return f.apply(this,arguments);
        var start=Date.now(),url='',method='GET',bd=null,rh=[];
        try{
          var isReq=!!input&&typeof input==='object'&&typeof input.url==='string';
          url=isReq?input.url:String(input);
          method=(init&&init.method)||(isReq&&input.method)||'GET';
          var um=String(method).toUpperCase();
          if(init&&init.body!==undefined&&init.body!==null)bd=describeBody(init.body);
          else if(isReq&&um!=='GET'&&um!=='HEAD')bd={k:'skip',why:'request'};
          if(isReq)rh=pick(input.headers,QHDR);
          if(init&&init.headers)rh=rh.concat(pick(init.headers,QHDR));
        }catch(e){}
        return f.apply(this,arguments).then(function(res){
          var ct='',cl=-1;
          try{ct=res.headers.get('content-type')||'';var l=res.headers.get('content-length');if(l!==null&&l!==''&&!isNaN(+l))cl=+l;}catch(e){}
          var d={ts:iso(start),u:cleanUrl(url),m:method,s:res.status,ct:ct,ms:Date.now()-start,qh:rh,rh:pick(res.headers,HDR),rl:cl};
          setBody(d,bd);
          if(bodyKind(ct))readBody(res,cl,function(t,n,why){d.rb=t;if(why)d.rc=why;if(cl<0&&n>=0)d.rl=n;fin(d,url,start);});
          else fin(d,url,start);
          return res;
        },function(e){
          var d={ts:iso(start),u:cleanUrl(url),m:method,s:0,ct:'',ms:Date.now()-start,qh:rh,rh:[]};
          setBody(d,bd);emit(d);
          throw e;
        });
      },
      open(m,u){
        if(st.on){try{xm.set(this,{m:m,u:cleanUrl(u),raw:String(u),h:[],b:null});}catch(e){}}
        return st.o.apply(this,arguments);
      },
      setRequestHeader(k,v){
        try{var r=xm.get(this);if(st.on&&r&&QHDR.test(k))r.h.push({name:k,value:String(v).slice(0,512)});}catch(e){}
        return st.h.apply(this,arguments);
      },
      send(b){
        var x=this;
        if(st.on){
          var r=xm.get(x),start=Date.now();
          try{if(r)r.b=describeBody(b);}catch(e){}
          x.addEventListener('loadend',function(){try{
            var h=[],raw=x.getAllResponseHeaders()||'';
            raw.trim().split(/[\r\n]+/).forEach(function(line){var p=line.indexOf(':');if(p>0){var k=line.slice(0,p).trim(),v=line.slice(p+1).trim();if(HDR.test(k))h.push({name:k,value:v.slice(0,512)});}});
            var ct=x.getResponseHeader('content-type')||'',d={ts:iso(start),u:r?r.u:'',m:r?r.m:'GET',s:x.status,ct:ct,ms:Date.now()-start,qh:r?r.h:[],rh:h};
            setBody(d,r&&r.b);
            if(bodyKind(ct)){
              var rt=x.responseType;
              if(!rt||rt==='text'){var t=x.responseText||'';d.rl=t.length;if(t.length<=CAP)d.rb=t;else{d.rb=null;d.rc='cut';}}
              else{d.rb=null;d.rc='type:'+rt;}
            }
            fin(d,r?r.raw:'',start);
          }catch(e){}});
        }
        return st.s.apply(this,arguments);
      },
      beacon(u,data){
        var bd=null,url='',t0=Date.now();
        if(st.on){try{bd=describeBody(data);url=cleanUrl(u);}catch(e){}}
        var r=st.bb.apply(this,arguments);
        if(st.on){try{var d={k:'beacon',ts:iso(t0),u:url,m:'POST',s:0,ct:'',ms:0,qh:[],rh:[],ok:!!r};setBody(d,bd);emit(d);}catch(e){}}
        return r;
      },
      wsSend(data){
        try{var i=wsi.get(this);if(st.on&&i)wsMsg(i,'send',data);}catch(e){}
        return st.wss.apply(this,arguments);
      }
    };
    // --- WebSocket: satu entri per koneksi, dikirim saat ditutup (atau saat uninstall) ---
    function wsMsg(i,type,data){
      if(type==='send')i.ns++;else i.nr++;
      if(i.msgs.length>=MSG){i.cut=true;return;}
      var m={type:type,time:Date.now()/1000};
      if(typeof data==='string'){m.opcode=1;m.len=data.length;m.data=data.length<=FCAP?data:null;}
      else{m.opcode=2;m.len=(data&&(data.byteLength!==undefined?data.byteLength:data.size))||0;m.data=null;}
      i.msgs.push(m);
    }
    function wsDone(i){
      if(i.done)return;i.done=true;
      var k=st.socks.indexOf(i);if(k>=0)st.socks.splice(k,1);
      emit({k:'ws',ts:iso(i.t0),u:i.u,m:'GET',s:i.opened?101:0,ct:'',ms:Date.now()-i.t0,qh:[],rh:[],wm:i.msgs,wn:{sent:i.ns,recv:i.nr,cut:i.cut}});
    }
    st.flush=function(){st.socks.slice().forEach(wsDone);};
    // --- Entri dokumen (main frame dan iframe) dari Navigation Timing ---
    function docEntry(){try{
      var nav=performance.getEntriesByType('navigation')[0];if(!nav)return;
      var dur=Math.round(nav.duration);
      var d={k:'doc',ts:iso(performance.timeOrigin+nav.startTime),u:cleanUrl(location.href),m:'GET',s:nav.responseStatus||0,ct:document.contentType||'text/html',ms:dur>0?dur:0,qh:[],rh:[],rl:nav.encodedBodySize>0?nav.encodedBodySize:-1};
      var p=tmOf(nav);if(p.hv)d.hv=p.hv;if(p.tm)d.tm=p.tm;
      emit(d);
    }catch(e){}}
    var fts={toString(){var o=hid.get(this);return nts.call(o||this);}}.toString;
    hid.set(fts,nts);st.fts=fts;
    try{Object.defineProperty(w,SLOT,{value:st,configurable:true,enumerable:false,writable:false});}catch(e){return;}
    if(st.f){w.fetch=fix(M.fetch,st.f);st.wf=w.fetch;}
    P.open=fix(M.open,st.o);st.wo=P.open;
    P.send=fix(M.send,st.s);st.ws=P.send;
    P.setRequestHeader=fix(M.setRequestHeader,st.h);st.wh=P.setRequestHeader;
    try{
      var NP=w.Navigator&&w.Navigator.prototype;
      if(NP&&typeof NP.sendBeacon==='function'){st.NP=NP;st.bb=NP.sendBeacon;NP.sendBeacon=fix(M.beacon,st.bb);st.bw=NP.sendBeacon;}
    }catch(e){}
    try{
      var WS=w.WebSocket;
      if(typeof WS==='function'&&typeof Proxy==='function'){
        st.WS=WS;st.wss=WS.prototype.send;
        var PX=new Proxy(WS,{construct:function(t,a,nt){
          var ws=Reflect.construct(t,a,nt);
          if(!st.on)return ws;
          try{
            var i={u:cleanUrl(a[0]),t0:Date.now(),msgs:[],ns:0,nr:0,cut:false,opened:false,done:false};
            wsi.set(ws,i);st.socks.push(i);
            ws.addEventListener('open',function(){i.opened=true;});
            ws.addEventListener('message',function(e){try{wsMsg(i,'receive',e.data);}catch(x){}});
            ws.addEventListener('close',function(){wsDone(i);});
          }catch(e){}
          return ws;
        }});
        hid.set(PX,WS);
        w.WebSocket=PX;st.WSp=PX;
        WS.prototype.send=fix(M.wsSend,st.wss);st.wsw=WS.prototype.send;
      }
    }catch(e){}
    try{Object.defineProperty(Function.prototype,'toString',{value:fts,writable:true,configurable:true,enumerable:false});}catch(e){}
    // --- Resource Timing: gambar/CSS/JS/font/media yang tidak lewat hook ---
    // fetch/XHR/beacon/iframe sudah dicatat hook atau entri dokumen, jadi dilewati.
    var RES_SKIP=/^(fetch|xmlhttprequest|beacon|iframe|frame|navigation|ping)$/i;
    try{
      if(typeof PerformanceObserver==='function'){
        st.po=new PerformanceObserver(function(list){
          if(!st.on)return;
          list.getEntries().forEach(function(e){
            try{
              var init=String(e.initiatorType||'');
              if(RES_SKIP.test(init))return;
              var o=tmOf(e);
              var d={ts:iso(performance.timeOrigin+e.startTime),u:cleanUrl(e.name),m:'GET',s:e.responseStatus>0?e.responseStatus:0,ct:'',ms:rnd(e.duration),qh:[],rh:[],ti:init.toLowerCase(),xs:e.transferSize,rl:e.encodedBodySize,dl:e.decodedBodySize};
              if(o.hv)d.hv=o.hv;
              if(o.tm)d.tm=o.tm;
              emit(d,'res');
            }catch(x){}
          });
        });
        st.po.observe({entryTypes:['resource']});
      }
    }catch(e){}
    try{
      if(document.readyState==='complete')docEntry();
      else w.addEventListener('load',function(){setTimeout(docEntry,0);});
    }catch(e){}
  })('__TOKEN__');''';

  static const _uninstall = r'''(function(){try{
    var SLOT='__SLOT__',w=window,d=Object.getOwnPropertyDescriptor(w,SLOT),st=d&&d.value;
    if(!st)return;
    try{if(st.flush)st.flush();}catch(e){}
    st.on=false;
    try{if(st.po)st.po.disconnect();}catch(e){}
    var P=XMLHttpRequest.prototype;
    if(st.wf&&w.fetch===st.wf)w.fetch=st.f;
    if(P.open===st.wo)P.open=st.o;
    if(P.send===st.ws)P.send=st.s;
    if(P.setRequestHeader===st.wh)P.setRequestHeader=st.h;
    if(st.NP&&st.NP.sendBeacon===st.bw)st.NP.sendBeacon=st.bb;
    if(st.WS){
      if(w.WebSocket===st.WSp)w.WebSocket=st.WS;
      if(st.WS.prototype.send===st.wsw)st.WS.prototype.send=st.wss;
    }
    if(Function.prototype.toString===st.fts)Object.defineProperty(Function.prototype,'toString',{value:st.nts,writable:true,configurable:true,enumerable:false});
    delete w[SLOT];
  }catch(e){}})();''';
}
