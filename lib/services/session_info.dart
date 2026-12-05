import 'dart:convert';
import '../models/identity_profile.dart';

/// Satu parameter identitas di URL (ot, ops, ao, or, __hv, __sv, atau lain).
class UrlIdentifier {
  final String name;

  /// null = parameter tidak ada di URL.
  final String? value;
  final String meaning;

  /// true bila nama termasuk daftar parameter yang dikenali.
  final bool known;

  const UrlIdentifier({
    required this.name,
    this.value,
    required this.meaning,
    this.known = true,
  });

  bool get present => value != null;
}

/// Seberapa jauh sebuah identitas dapat dibaca dari sesi ini.
enum ExposureStatus {
  /// Nilainya benar-benar terbaca dari halaman (JavaScript).
  readable('Terbaca halaman'),

  /// Ada penanda, tetapi fungsi aslinya hanya bisa dipastikan server.
  possible('Kemungkinan'),

  /// Tidak bisa dibaca JavaScript halaman web (hanya app native).
  notReadable('Tidak terbaca halaman'),

  /// Dibuat/disimpan/dilihat server, tidak terlihat dari sisi klien.
  serverOnly('Hanya server');

  final String label;
  const ExposureStatus(this.label);
}

/// Satu baris tabel "Identitas — Sumber" ditambah kondisi sesi ini.
class IdentityRow {
  final String label; // Identitas
  final String source; // Sumber
  final ExposureStatus status;
  final String value; // ringkasan nilai pada sesi ini
  final String? note; // catatan: apa yang WRT ubah / tidak ubah

  const IdentityRow({
    required this.label,
    required this.source,
    required this.status,
    required this.value,
    this.note,
  });
}

/// Logika murni (tanpa Flutter/WebView) untuk panel Info sesi.
class SessionInfo {
  /// Parameter URL yang dikenali. Arti di sini hanya dugaan dari nama.
  static const knownParams = <String, String>{
    'ot': 'Token identitas, sesi, atau pengenal player',
    'ops': 'Token sesi atau otorisasi',
    'ao': 'Parameter konfigurasi atau identifikasi',
    'or': 'Parameter tambahan atau referensi',
    '__hv': 'Token validasi atau data sesi',
    '__sv': 'Token versi atau validasi',
  };

  static const urlCaveat =
      'Nama parameter tidak cukup untuk memastikan fungsi aslinya. Nilainya '
      'bisa berupa token acak, data terenkripsi, atau referensi yang hanya '
      'dimengerti server.';

  /// Urai query URL. Parameter yang dikenali selalu muncul lebih dulu (kosong
  /// bila tidak ada di URL), disusul parameter lain sesuai urutan di URL.
  static List<UrlIdentifier> parseUrl(String url) {
    Map<String, List<String>> all = const {};
    try {
      all = Uri.parse(url).queryParametersAll;
    } catch (_) {
      // URL rusak / persen-enkode tidak valid: anggap tanpa parameter.
    }
    final out = <UrlIdentifier>[];
    knownParams.forEach((name, meaning) {
      final vals = all[name];
      if (vals == null || vals.isEmpty) {
        out.add(UrlIdentifier(name: name, meaning: meaning));
      } else {
        for (final v in vals) {
          out.add(UrlIdentifier(name: name, value: v, meaning: meaning));
        }
      }
    });
    all.forEach((name, vals) {
      if (knownParams.containsKey(name)) return;
      for (final v in vals) {
        out.add(UrlIdentifier(
          name: name,
          value: v,
          meaning: 'Parameter lain (fungsi tidak diketahui)',
          known: false,
        ));
      }
    });
    return out;
  }

  /// Samarkan nilai token: tampilkan sedikit awal/akhir dan panjangnya.
  static String maskToken(String v) {
    if (v.isEmpty) return '(kosong)';
    if (v.length <= 8) return '•' * v.length;
    return '${v.substring(0, 4)}…${v.substring(v.length - 2)} '
        '(${v.length} karakter)';
  }

  /// URL tanpa query dan fragmen (query bisa berisi token).
  static String stripQuery(String url) {
    final u = Uri.tryParse(url);
    if (u == null || !u.hasScheme || u.host.isEmpty) return '';
    final port = u.hasPort ? ':${u.port}' : '';
    return '${u.scheme}://${u.host}$port${u.path}';
  }

  /// JS yang dijalankan di halaman; hasilnya string JSON. Hanya membaca
  /// (nama cookie/kunci storage, bukan isinya) dan tidak mengubah apa pun.
  static const probeScript = r'''
(function(){
  function t(f, d){ try { var v = f(); return (v === undefined) ? d : v; } catch(e){ return d; } }
  function h(s){ var x = 5381; for (var i = 0; i < s.length; i++) { x = ((x << 5) + x + s.charCodeAt(i)) | 0; } return (x >>> 0).toString(16); }
  var r = {};
  r.ua = t(function(){ return navigator.userAgent; }, null);
  r.platform = t(function(){ return navigator.platform; }, null);
  r.lang = t(function(){ return navigator.language; }, null);
  r.langs = t(function(){ return (navigator.languages || []).join(','); }, null);
  r.tz = t(function(){ return Intl.DateTimeFormat().resolvedOptions().timeZone; }, null);
  r.tzOffset = t(function(){ return new Date().getTimezoneOffset(); }, null);
  r.sw = t(function(){ return screen.width; }, null);
  r.sh = t(function(){ return screen.height; }, null);
  r.dpr = t(function(){ return window.devicePixelRatio; }, null);
  r.depth = t(function(){ return screen.colorDepth; }, null);
  r.cores = t(function(){ return navigator.hardwareConcurrency; }, null);
  r.mem = t(function(){ return navigator.deviceMemory; }, null);
  r.touch = t(function(){ return navigator.maxTouchPoints; }, null);
  r.webdriver = t(function(){ return navigator.webdriver === true; }, false);
  r.webrtc = t(function(){ return typeof window.RTCPeerConnection === 'function'; }, false);
  r.cookieNames = t(function(){
    return document.cookie ? document.cookie.split(';').map(function(c){ return c.split('=')[0].trim(); }).filter(Boolean) : [];
  }, []);
  r.lsKeys = t(function(){ return Object.keys(localStorage); }, null);
  r.ssKeys = t(function(){ return Object.keys(sessionStorage); }, null);
  r.canvas = t(function(){
    var c = document.createElement('canvas'); c.width = 200; c.height = 40;
    var x = c.getContext('2d'); x.textBaseline = 'top'; x.font = '14px Arial';
    x.fillStyle = '#f60'; x.fillRect(10, 5, 80, 20);
    x.fillStyle = '#069'; x.fillText('WRT probe 1.0', 4, 10);
    return h(c.toDataURL());
  }, null);
  r.gl = t(function(){
    var c = document.createElement('canvas');
    var g = c.getContext('webgl') || c.getContext('experimental-webgl');
    if (!g) return null;
    var e = g.getExtension('WEBGL_debug_renderer_info');
    return {
      vendor: String(e ? g.getParameter(e.UNMASKED_VENDOR_WEBGL) : g.getParameter(g.VENDOR)),
      renderer: String(e ? g.getParameter(e.UNMASKED_RENDERER_WEBGL) : g.getParameter(g.RENDERER))
    };
  }, null);
  r.fp = h([r.ua, r.platform, r.lang, r.tz, r.sw + 'x' + r.sh, r.cores, r.mem, r.canvas, r.gl ? r.gl.renderer : ''].join('|'));
  return JSON.stringify(r);
})()
''';

  /// Urai hasil [probeScript] (sudah didekode dari bungkus JSON Android).
  static Map<String, dynamic>? parseProbe(String text) {
    try {
      final d = jsonDecode(text);
      if (d is Map) return Map<String, dynamic>.from(d);
    } catch (_) {}
    return null;
  }

  // ---- Penyusun tabel Identitas / Sumber ----

  static String? _str(Map<String, dynamic>? m, String k) {
    final v = m?[k];
    if (v == null) return null;
    final s = v.toString();
    return s.isEmpty ? null : s;
  }

  static List<String>? _list(Map<String, dynamic>? m, String k) {
    final v = m?[k];
    if (v is! List) return null;
    return v.map((e) => e.toString()).toList();
  }

  static String _names(List<String> names, {int max = 4}) {
    if (names.isEmpty) return '';
    final shown = names.take(max).join(', ');
    final more = names.length - max;
    return more > 0 ? '$shown (+$more)' : shown;
  }

  static final _sessionLike = RegExp(r'sess|sid|token|auth|jwt', caseSensitive: false);
  static final _idLike =
      RegExp(r'(^|[^a-z])(id|uid|uuid|guid)([^a-z]|$)|device|visitor|client|token|user',
          caseSensitive: false);

  /// Susun 14 baris identitas. [live] null bila JavaScript mati / pembacaan
  /// gagal: nilai yang tidak bisa diketahui ditandai belum dibaca.
  static List<IdentityRow> buildRows({
    required IdentityProfile profile,
    required Map<String, dynamic>? live,
    required List<UrlIdentifier> urlIds,
    required bool desktopMode,
    required bool proxyActive,
  }) {
    const unread = 'Belum dibaca dari halaman';
    bool hasUrl(String n) => urlIds.any((e) => e.name == n && e.present);

    // Cookie
    final cookies = _list(live, 'cookieNames');
    final cookieRow = IdentityRow(
      label: 'Cookie ID',
      source: 'Cookie browser',
      status: cookies == null ? ExposureStatus.possible : ExposureStatus.readable,
      value: cookies == null
          ? unread
          : cookies.isEmpty
              ? '0 cookie terlihat JavaScript'
              : '${cookies.length} cookie terlihat: ${_names(cookies)}',
      note: 'Cookie HttpOnly tidak terlihat JavaScript tetapi tetap dikirim '
          'ke server. Hapus lewat "Hapus cookie & cache, muat ulang".',
    );

    // Session ID
    final sessionHints = <String>[
      for (final c in cookies ?? const <String>[])
        if (_sessionLike.hasMatch(c)) 'cookie $c',
      for (final n in const ['ops', 'ot', '__hv'])
        if (hasUrl(n)) 'parameter URL $n',
    ];
    final sessionRow = IdentityRow(
      label: 'Session ID',
      source: 'Sesi login atau kunjungan',
      status: ExposureStatus.possible,
      value: sessionHints.isEmpty
          ? 'Tidak ada penanda jelas di URL / cookie yang terlihat'
          : 'Kemungkinan lewat ${sessionHints.join(', ')}',
      note: 'Server bisa membuat sesi sendiri tanpa penanda yang terlihat.',
    );

    // Local Storage
    final ls = _list(live, 'lsKeys');
    final ss = _list(live, 'ssKeys');
    final idKeys = <String>[
      ...?ls?.where(_idLike.hasMatch),
      ...?ss?.where(_idLike.hasMatch),
    ];
    final storageRow = IdentityRow(
      label: 'Local Storage ID',
      source: 'Data tersimpan di browser',
      status: ls == null ? ExposureStatus.possible : ExposureStatus.readable,
      value: ls == null
          ? unread
          : 'localStorage ${ls.length} kunci, sessionStorage ${ss?.length ?? 0} kunci'
              '${idKeys.isEmpty ? '' : '; mirip ID: ${_names(idKeys)}'}',
      note: 'Hanya nama kunci yang dibaca, bukan isinya. Dibersihkan oleh '
          '"Hapus cookie & cache, muat ulang".',
    );

    // WebView
    final ua = _str(live, 'ua');
    final isWv = ua != null && ua.contains('; wv)');
    final chrome = ua == null
        ? null
        : RegExp(r'Chrome/([\d.]+)').firstMatch(ua)?.group(1);
    final webViewRow = IdentityRow(
      label: 'WebView ID',
      source: 'Lingkungan WebView Android',
      status: ua == null ? ExposureStatus.possible : ExposureStatus.readable,
      value: ua == null
          ? unread
          : '${isWv ? 'Android WebView (penanda "wv" ada)' : 'Penanda "wv" tidak ada di UA'}'
              '${chrome == null ? '' : ', Chrome $chrome'}',
      note: 'Dilihat dari bentuk User-Agent.',
    );

    // User-Agent
    final profileUa = profile.effectiveUserAgent;
    final effectiveUa = ua ?? (profileUa.isEmpty ? null : profileUa);
    final uaOrigin = desktopMode
        ? 'Diganti mode desktop WRT.'
        : profile.userAgent.isNotEmpty
            ? 'Diganti profil WRT (User-Agent manual).'
            : profileUa.isNotEmpty
                ? 'Disusun profil WRT dari model perangkat dan versi Android.'
                : 'UA asli WebView (memuat versi Android dan sering model perangkat).';
    final uaRow = IdentityRow(
      label: 'User-Agent',
      source: 'Merek, model, versi OS atau browser',
      status: effectiveUa == null ? ExposureStatus.possible : ExposureStatus.readable,
      value: effectiveUa ?? unread,
      note: uaOrigin,
    );

    // Android ID / Advertising ID
    const androidRow = IdentityRow(
      label: 'Android ID',
      source: 'Identitas Android pada lingkup tertentu',
      status: ExposureStatus.notReadable,
      value: 'Tidak bisa dibaca JavaScript halaman web',
      note: 'Hanya app native yang bisa membacanya. WRT tidak membaca Android ID.',
    );
    const adRow = IdentityRow(
      label: 'Advertising ID',
      source: 'ID iklan perangkat',
      status: ExposureStatus.notReadable,
      value: 'Tidak bisa dibaca JavaScript halaman web',
      note: 'Hanya app native (dengan layanan Google Play) yang bisa membacanya. '
          'WRT tidak membaca ID iklan.',
    );

    // IP
    final webrtcOn = live?['webrtc'] == true;
    final ipRow = IdentityRow(
      label: 'IP Address',
      source: 'Koneksi internet',
      status: ExposureStatus.serverOnly,
      value: (proxyActive
              ? 'Dilihat server lewat proxy profil'
              : 'Dilihat server: IP koneksi perangkat') +
          (live == null
              ? ''
              : webrtcOn
                  ? '. WebRTC aktif: alamat IP bisa bocor lewat WebRTC'
                  : '. WebRTC tidak tersedia di halaman'),
      note: 'JavaScript tidak bisa membaca IP publik langsung. Lihat angkanya '
          'di Diagnosa jaringan (panel Kopilot).',
    );

    // Fingerprint
    final fp = _str(live, 'fp');
    final fpRow = IdentityRow(
      label: 'Browser Fingerprint',
      source: 'Gabungan karakteristik browser',
      status: fp == null ? ExposureStatus.possible : ExposureStatus.readable,
      value: fp == null ? unread : 'Ringkasan lokal: $fp',
      note: 'Gabungan UA, platform, bahasa, zona waktu, layar, core, memori, '
          'canvas, dan WebGL. Ringkasan ini hanya untuk membandingkan antar '
          'profil di app; situs memakai rumus sendiri.',
    );

    // Canvas / WebGL
    final canvas = _str(live, 'canvas');
    final gl = live?['gl'];
    final glText = gl is Map ? '${gl['vendor']} / ${gl['renderer']}' : null;
    final canvasRow = IdentityRow(
      label: 'Canvas / WebGL Fingerprint',
      source: 'Karakteristik rendering grafis',
      status: live == null ? ExposureStatus.possible : ExposureStatus.readable,
      value: live == null
          ? unread
          : 'Canvas: ${canvas ?? 'tidak tersedia'}; '
              'WebGL: ${glText ?? 'tidak tersedia'}',
      note: 'Canvas diberi derau dari seed profil WRT. WebGL tidak diubah WRT, '
          'jadi vendor/renderer GPU asli tetap terlihat.',
    );

    // Layar
    final sw = _str(live, 'sw') ?? '${profile.screenWidth}';
    final sh = _str(live, 'sh') ?? '${profile.screenHeight}';
    final dpr = _str(live, 'dpr');
    final depth = _str(live, 'depth');
    final screenRow = IdentityRow(
      label: 'Screen Resolution',
      source: 'Ukuran layar dan karakteristik display',
      status: live == null ? ExposureStatus.possible : ExposureStatus.readable,
      value: '$sw×$sh'
          '${dpr == null ? '' : ', DPR $dpr'}'
          '${depth == null ? '' : ', $depth-bit'}',
      note: 'Lebar/tinggi diganti profil WRT. DPR dan kedalaman warna tetap '
          'dari WebView asli.',
    );

    // Akun, Player, Server
    const accountRow = IdentityRow(
      label: 'Account ID',
      source: 'Identitas akun yang terdaftar',
      status: ExposureStatus.serverOnly,
      value: 'Hanya ada bila Anda login di situs',
      note: 'WRT tidak membaca akun. Ada di server dan bisa ikut di cookie / '
          'halaman setelah login.',
    );
    final playerRow = IdentityRow(
      label: 'Player ID',
      source: 'ID yang diberikan sistem game',
      status: hasUrl('ot') ? ExposureStatus.possible : ExposureStatus.serverOnly,
      value: hasUrl('ot')
          ? 'Parameter ot ada di URL (kemungkinan pengenal player)'
          : 'Tidak ada penanda di URL',
      note: 'Hanya server situs yang tahu arti sebenarnya.',
    );
    const serverRow = IdentityRow(
      label: 'Server-side Device ID',
      source: 'Pengenal perangkat yang dibuat atau disimpan server',
      status: ExposureStatus.serverOnly,
      value: 'Tidak terlihat dari sisi klien',
      note: 'Server bisa mengaitkan cookie, IP, dan fingerprint. Dikurangi '
          'dengan hapus cookie & storage serta mengganti proxy; tidak bisa '
          'dihapus dari sisi app.',
    );

    return [
      cookieRow,
      sessionRow,
      storageRow,
      webViewRow,
      uaRow,
      androidRow,
      adRow,
      ipRow,
      fpRow,
      canvasRow,
      screenRow,
      accountRow,
      playerRow,
      serverRow,
    ];
  }

  /// Laporan teks untuk disalin. Token di URL disamarkan; query tidak ikut.
  static String formatReport({
    required String url,
    required List<UrlIdentifier> urlIds,
    required List<IdentityRow> rows,
    required String profileName,
  }) {
    final b = StringBuffer()
      ..writeln('Info sesi WRT')
      ..writeln('Profil: $profileName')
      ..writeln('Halaman: ${stripQuery(url)}')
      ..writeln()
      ..writeln('1. ID dan identitas dari URL');
    for (final e in urlIds) {
      b.writeln(e.present
          ? '- ${e.name} = ${maskToken(e.value!)}  (${e.meaning})'
          : '- ${e.name}: tidak ada');
    }
    b
      ..writeln(urlCaveat)
      ..writeln()
      ..writeln('2. Identitas browser dan perangkat yang mungkin terbaca');
    for (final r in rows) {
      b.writeln('- ${r.label} [${r.status.label}] — ${r.source}: ${r.value}');
    }
    return b.toString().trimRight();
  }
}
