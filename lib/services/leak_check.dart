import 'dart:convert';
import 'dart:math' as math;
import 'ip_guard.dart' show locationVsExitWarning;
import 'network_diagnostics.dart' show IpResult, maskIp, sameIp;

/// Logika murni Skor kebocoran: tanpa jaringan, tanpa WebView. Pengukuran
/// dikumpulkan di `leak_probe.dart`; di sini hanya penilaian, saran, dan
/// laporan yang aman dibagikan (IP disamarkan, koordinat tidak dicetak).

enum LeakStatus { ok, warn, fail, unknown }

String leakStatusLabel(LeakStatus s) => switch (s) {
      LeakStatus.ok => 'Aman',
      LeakStatus.warn => 'Perhatian',
      LeakStatus.fail => 'Bocor',
      LeakStatus.unknown => 'Tidak terukur',
    };

class LeakCheck {
  final String id; // ip | webrtc | dns | geo | timezone | language
  final String title;
  final LeakStatus status;
  final String detail;
  final String? advice;
  final int weight;

  const LeakCheck({
    required this.id,
    required this.title,
    required this.status,
    required this.detail,
    this.advice,
    required this.weight,
  });
}

// ---------------------------------------------------------------------------
// Masukan hasil pengukuran
// ---------------------------------------------------------------------------

/// Hasil uji WebRTC di halaman uji.
class WebRtcProbe {
  /// RTCPeerConnection ada dan bisa dibuat. false = diblokir / tidak ada.
  final bool available;

  /// Alamat lokal (bukan mDNS), mis. 192.168.1.5.
  final List<String> hostIps;

  /// Alamat publik yang dilaporkan STUN (server-reflexive).
  final List<String> publicIps;
  final int mdnsCount;
  final bool timedOut;
  final String? error;

  const WebRtcProbe({
    required this.available,
    this.hostIps = const [],
    this.publicIps = const [],
    this.mdnsCount = 0,
    this.timedOut = false,
    this.error,
  });

  /// Dari daftar string kandidat ICE (`candidate:... typ srflx ...`).
  factory WebRtcProbe.fromCandidates(
    List<String> candidates, {
    bool available = true,
    bool timedOut = false,
    String? error,
  }) {
    final host = <String>{};
    final pub = <String>{};
    var mdns = 0;
    for (final c in candidates) {
      final p = parseIceCandidate(c);
      if (p == null) continue;
      if (p.address.endsWith('.local')) {
        mdns++;
      } else if (p.type == 'host') {
        host.add(p.address);
      } else if (p.type == 'srflx' || p.type == 'prflx') {
        pub.add(p.address);
      }
    }
    return WebRtcProbe(
      available: available,
      hostIps: host.toList(),
      publicIps: pub.toList(),
      mdnsCount: mdns,
      timedOut: timedOut,
      error: error,
    );
  }

  factory WebRtcProbe.fromJson(Map<String, dynamic> j) {
    final cands = (j['candidates'] is List)
        ? (j['candidates'] as List).map((e) => '$e').toList()
        : <String>[];
    return WebRtcProbe.fromCandidates(
      cands,
      available: j['available'] != false,
      timedOut: j['timedOut'] == true,
      error: j['error'] is String ? j['error'] as String : null,
    );
  }
}

class IceCandidate {
  final String address;
  final String type;
  const IceCandidate(this.address, this.type);
}

/// Contoh: `candidate:842163049 1 udp 1677729535 203.0.113.5 46783 typ srflx`.
IceCandidate? parseIceCandidate(String raw) {
  final t = raw.trim().split(RegExp(r'\s+'));
  if (t.length < 8) return null;
  final typIdx = t.indexOf('typ');
  if (typIdx < 0 || typIdx + 1 >= t.length) return null;
  final addr = t[4];
  if (addr.isEmpty) return null;
  return IceCandidate(addr, t[typIdx + 1]);
}

/// Konfigurasi DNS jaringan aktif (dari native).
class DnsInfo {
  final bool known;
  final List<String> servers;
  final bool privateDnsActive;
  final String? privateDnsHost;

  const DnsInfo({
    this.known = false,
    this.servers = const [],
    this.privateDnsActive = false,
    this.privateDnsHost,
  });

  factory DnsInfo.fromMap(Map<String, dynamic> m) => DnsInfo(
        known: m['known'] == true,
        servers: (m['servers'] is List)
            ? (m['servers'] as List).map((e) => '$e').toList()
            : const [],
        privateDnsActive: m['privateDnsActive'] == true,
        privateDnsHost:
            (m['privateDnsHost'] is String && (m['privateDnsHost'] as String).isNotEmpty)
                ? m['privateDnsHost'] as String
                : null,
      );
}

/// Apa yang dilihat sebuah halaman web (hasil JS di WebView uji).
class PagePersona {
  final String? timezone;
  final int? offsetMinutes; // Date.getTimezoneOffset()
  final String? language;
  final List<String> languages;

  /// ok | denied | unavailable | timeout | error | untested
  final String geoState;
  final double? geoLat;
  final double? geoLng;
  final double? geoAccuracy;

  const PagePersona({
    this.timezone,
    this.offsetMinutes,
    this.language,
    this.languages = const [],
    this.geoState = 'untested',
    this.geoLat,
    this.geoLng,
    this.geoAccuracy,
  });

  factory PagePersona.fromJson(Map<String, dynamic> j) {
    final geo = j['geo'] is Map ? Map<String, dynamic>.from(j['geo'] as Map) : const {};
    double? d(Object? v) => v is num ? v.toDouble() : null;
    return PagePersona(
      timezone: j['tz'] is String && (j['tz'] as String).isNotEmpty ? j['tz'] as String : null,
      offsetMinutes: j['offset'] is num ? (j['offset'] as num).toInt() : null,
      language: j['lang'] is String && (j['lang'] as String).isNotEmpty ? j['lang'] as String : null,
      languages: j['langs'] is List ? (j['langs'] as List).map((e) => '$e').toList() : const [],
      geoState: geo['state'] is String ? geo['state'] as String : 'untested',
      geoLat: d(geo['lat']),
      geoLng: d(geo['lng']),
      geoAccuracy: d(geo['acc']),
    );
  }

  static PagePersona? tryParse(String raw) {
    try {
      final j = jsonDecode(raw);
      return j is Map ? PagePersona.fromJson(Map<String, dynamic>.from(j)) : null;
    } catch (_) {
      return null;
    }
  }
}

/// Nilai yang SEHARUSNYA dilihat situs, menurut profil / lokasi / skenario.
class ExpectedPersona {
  final String? timezone;
  final int? offsetSeconds;
  final String? language;
  final double? lat;
  final double? lng;
  final double accuracyM;

  const ExpectedPersona({
    this.timezone,
    this.offsetSeconds,
    this.language,
    this.lat,
    this.lng,
    this.accuracyM = 10,
  });

  bool get hasLocation => lat != null && lng != null;
}

class LeakInputs {
  final IpResult? direct;
  final IpResult? exit;

  /// Aturan proxy yang dipakai; kosong = tanpa proxy.
  final String proxyRule;

  /// Profil menuntut proxy tetapi tidak ada yang bisa dipakai.
  final bool proxyRequiredFailed;
  final String? proxyError;
  final WebRtcProbe? webRtc;
  final DnsInfo? dns;
  final PagePersona? page;
  final ExpectedPersona expected;

  /// Zona waktu asli perangkat (untuk mendeteksi kebocoran zona asli).
  final String? deviceTimezone;

  const LeakInputs({
    this.direct,
    this.exit,
    this.proxyRule = '',
    this.proxyRequiredFailed = false,
    this.proxyError,
    this.webRtc,
    this.dns,
    this.page,
    this.expected = const ExpectedPersona(),
    this.deviceTimezone,
  });

  bool get hasProxy => proxyRule.trim().isNotEmpty;
}

// ---------------------------------------------------------------------------
// Penilaian
// ---------------------------------------------------------------------------

class LeakReport {
  final List<LeakCheck> checks;
  final int score; // 0..100
  final String grade; // A..E
  final bool capped;
  final DateTime at;

  const LeakReport({
    required this.checks,
    required this.score,
    required this.grade,
    required this.capped,
    required this.at,
  });

  LeakCheck? check(String id) {
    for (final c in checks) {
      if (c.id == id) return c;
    }
    return null;
  }

  bool get incomplete => checks.any((c) => c.status == LeakStatus.unknown);

  /// Saran, urut dari yang paling parah lalu paling berbobot.
  List<String> get advice {
    final list = checks
        .where((c) => c.status != LeakStatus.ok && (c.advice ?? '').isNotEmpty)
        .toList()
      ..sort((a, b) {
        final s = _severity(b.status) - _severity(a.status);
        return s != 0 ? s : b.weight - a.weight;
      });
    return [for (final c in list) c.advice!];
  }
}

int _severity(LeakStatus s) => switch (s) {
      LeakStatus.fail => 3,
      LeakStatus.warn => 2,
      LeakStatus.unknown => 1,
      LeakStatus.ok => 0,
    };

double _points(LeakStatus s) => switch (s) {
      LeakStatus.ok => 1.0,
      LeakStatus.warn => 0.5,
      LeakStatus.unknown => 0.5,
      LeakStatus.fail => 0.0,
    };

String gradeFor(int score) {
  if (score >= 90) return 'A';
  if (score >= 75) return 'B';
  if (score >= 60) return 'C';
  if (score >= 40) return 'D';
  return 'E';
}

const _wIp = 30, _wRtc = 25, _wDns = 15, _wGeo = 15, _wTz = 10, _wLang = 5;

LeakReport evaluateLeaks(LeakInputs i, {DateTime? now}) {
  final checks = <LeakCheck>[
    _checkIp(i),
    _checkWebRtc(i),
    _checkDns(i),
    _checkGeo(i),
    _checkTimezone(i),
    _checkLanguage(i),
  ];
  var sum = 0.0;
  for (final c in checks) {
    sum += c.weight * _points(c.status);
  }
  var score = sum.round().clamp(0, 100);

  // Batas: IP asli yang terlihat (atau WebRTC yang membocorkannya) tidak bisa
  // diimbangi oleh nilai bagus di pemeriksaan lain.
  var capped = false;
  final ip = checks.firstWhere((c) => c.id == 'ip');
  final rtc = checks.firstWhere((c) => c.id == 'webrtc');
  if (ip.status == LeakStatus.fail && score > 40) {
    score = 40;
    capped = true;
  } else if (rtc.status == LeakStatus.fail && score > 60) {
    score = 60;
    capped = true;
  }
  return LeakReport(
    checks: checks,
    score: score,
    grade: gradeFor(score),
    capped: capped,
    at: now ?? DateTime.now(),
  );
}

String _ipLabel(IpResult r) =>
    '${maskIp(r.ip!)}${(r.country ?? '').isEmpty ? '' : ' (${r.country})'}';

LeakCheck _checkIp(LeakInputs i) {
  const title = 'IP';
  if (i.proxyRequiredFailed) {
    return LeakCheck(
      id: 'ip',
      title: title,
      weight: _wIp,
      status: LeakStatus.fail,
      detail: 'Profil meminta proxy, tetapi tidak ada proxy yang bekerja'
          '${(i.proxyError ?? '').isEmpty ? '' : ' (${i.proxyError})'}. '
          'Tanpa proxy situs melihat IP asli.',
      advice: 'Perbaiki atau ganti proxy lewat Daftar proxy, lalu periksa ulang.',
    );
  }
  final exit = i.exit;
  if (exit == null || !exit.ok) {
    return LeakCheck(
      id: 'ip',
      title: title,
      weight: _wIp,
      status: LeakStatus.unknown,
      detail: 'IP keluar tidak bisa diukur'
          '${(exit?.error ?? '').isEmpty ? '' : ' (${exit!.error})'}.',
      advice: 'Pastikan perangkat online, lalu ulangi pemeriksaan.',
    );
  }
  if (!i.hasProxy) {
    return LeakCheck(
      id: 'ip',
      title: title,
      weight: _wIp,
      status: LeakStatus.warn,
      detail: 'Tanpa proxy: situs melihat IP asli ${_ipLabel(exit)}.',
      advice: 'Pasang proxy lewat Daftar proxy dan pilih di profil bila IP perlu '
          'disembunyikan.',
    );
  }
  final d = i.direct;
  if (d != null && d.ok && sameIp(d.ip!, exit.ip!)) {
    return LeakCheck(
      id: 'ip',
      title: title,
      weight: _wIp,
      status: LeakStatus.fail,
      detail: 'Proxy tidak mengubah IP: situs tetap melihat IP asli '
          '${_ipLabel(exit)}.',
      advice: 'Proxy tidak bekerja untuk WebView. Coba proxy lain atau cek '
          'host, port, dan login.',
    );
  }
  return LeakCheck(
    id: 'ip',
    title: title,
    weight: _wIp,
    status: LeakStatus.ok,
    detail: 'IP keluar ${_ipLabel(exit)} lewat proxy; IP asli tidak terlihat'
        '${d == null || !d.ok ? ' (IP asli tidak sempat diukur untuk pembanding)' : ''}.',
  );
}

LeakCheck _checkWebRtc(LeakInputs i) {
  const title = 'WebRTC';
  final w = i.webRtc;
  if (w == null) {
    return const LeakCheck(
      id: 'webrtc',
      title: title,
      weight: _wRtc,
      status: LeakStatus.unknown,
      detail: 'Uji WebRTC tidak berjalan.',
      advice: 'Ulangi pemeriksaan.',
    );
  }
  if (!w.available) {
    return const LeakCheck(
      id: 'webrtc',
      title: title,
      weight: _wRtc,
      status: LeakStatus.ok,
      detail: 'WebRTC diblokir di halaman: tidak ada bocoran lewat STUN.',
    );
  }
  final exitIp = (i.exit != null && i.exit!.ok) ? i.exit!.ip! : null;
  final leaked = [
    for (final ip in w.publicIps)
      if (exitIp == null || !sameIp(ip, exitIp)) ip
  ];
  if (leaked.isNotEmpty) {
    return LeakCheck(
      id: 'webrtc',
      title: title,
      weight: _wRtc,
      status: LeakStatus.fail,
      detail: 'WebRTC membocorkan IP publik ${leaked.map(maskIp).join(', ')} '
          'yang berbeda dari IP keluar. UDP WebRTC tidak lewat proxy HTTP.',
      advice: 'Aktifkan "Blokir WebRTC" di profil identitas yang dipakai.',
    );
  }
  if (w.hostIps.isNotEmpty) {
    return LeakCheck(
      id: 'webrtc',
      title: title,
      weight: _wRtc,
      status: LeakStatus.warn,
      detail: 'Alamat jaringan lokal terbaca: ${w.hostIps.map(maskIp).join(', ')}.',
      advice: 'Aktifkan "Blokir WebRTC" di profil agar alamat lokal tidak '
          'terbaca situs.',
    );
  }
  return LeakCheck(
    id: 'webrtc',
    title: title,
    weight: _wRtc,
    status: LeakStatus.ok,
    detail: w.mdnsCount > 0
        ? 'Hanya nama mDNS yang terlihat; tidak ada IP asli.'
        : 'Tidak ada kandidat yang membocorkan IP.',
  );
}

LeakCheck _checkDns(LeakInputs i) {
  const title = 'DNS';
  if (i.hasProxy) {
    return const LeakCheck(
      id: 'dns',
      title: title,
      weight: _wDns,
      status: LeakStatus.ok,
      detail: 'Dengan proxy, nama domain diselesaikan oleh proxy (bukan oleh '
          'resolver jaringan). Ini pemeriksaan konfigurasi, bukan uji resolver aktif.',
    );
  }
  final d = i.dns;
  if (d == null || !d.known) {
    return const LeakCheck(
      id: 'dns',
      title: title,
      weight: _wDns,
      status: LeakStatus.unknown,
      detail: 'Konfigurasi DNS jaringan tidak terbaca.',
    );
  }
  if (d.privateDnsActive) {
    return LeakCheck(
      id: 'dns',
      title: title,
      weight: _wDns,
      status: LeakStatus.warn,
      detail: 'Private DNS aktif'
          '${d.privateDnsHost == null ? '' : ' (${d.privateDnsHost})'}: '
          'kueri terenkripsi, tetapi penyedia DNS tetap melihat domain yang '
          'dibuka.',
      advice: 'Pakai proxy agar nama domain tidak lewat resolver perangkat.',
    );
  }
  return LeakCheck(
    id: 'dns',
    title: title,
    weight: _wDns,
    status: LeakStatus.warn,
    detail: 'DNS lewat server jaringan '
        '${d.servers.isEmpty ? '' : '(${d.servers.take(2).map(maskIp).join(', ')}) '}'
        'tanpa enkripsi; penyedia jaringan melihat domain yang dibuka.',
    advice: 'Aktifkan Private DNS di pengaturan jaringan Android, atau pakai '
        'proxy.',
  );
}

double _distanceMeters(double la1, double ln1, double la2, double ln2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLa = rad(la2 - la1);
  final dLn = rad(ln2 - ln1);
  final a = math.sin(dLa / 2) * math.sin(dLa / 2) +
      math.cos(rad(la1)) * math.cos(rad(la2)) * math.sin(dLn / 2) * math.sin(dLn / 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}

String _fmtDistance(double m) =>
    m >= 1000 ? '${(m / 1000).toStringAsFixed(1)} km' : '${m.round()} m';

LeakCheck _checkGeo(LeakInputs i) {
  const title = 'Geolokasi';
  final e = i.expected;
  final p = i.page;
  if (!e.hasLocation) {
    return const LeakCheck(
      id: 'geo',
      title: title,
      weight: _wGeo,
      status: LeakStatus.warn,
      detail: 'Tidak ada lokasi tiruan aktif: situs yang meminta izin lokasi '
          'bisa membaca posisi asli.',
      advice: 'Pilih lokasi di layar Lokasi (Gunakan lokasi ini).',
    );
  }
  if (p == null) {
    return const LeakCheck(
      id: 'geo',
      title: title,
      weight: _wGeo,
      status: LeakStatus.unknown,
      detail: 'Halaman uji tidak berjalan.',
    );
  }
  switch (p.geoState) {
    case 'ok':
      if (p.geoLat == null || p.geoLng == null) break;
      final dist = _distanceMeters(e.lat!, e.lng!, p.geoLat!, p.geoLng!);
      final tol = math.max(e.accuracyM * 4, 300.0);
      if (dist > tol) {
        return LeakCheck(
          id: 'geo',
          title: title,
          weight: _wGeo,
          status: LeakStatus.fail,
          detail: 'Posisi yang dibaca halaman berjarak ${_fmtDistance(dist)} '
              'dari lokasi target: posisi asli kemungkinan bocor.',
          advice: 'Pastikan lokasi custom aktif dan buka situs lewat WRT Web, '
              'bukan browser lain.',
        );
      }
      final warn = locationVsExitWarning(e.lat!, e.lng!, i.exit?.country);
      if (warn != null) {
        return LeakCheck(
          id: 'geo',
          title: title,
          weight: _wGeo,
          status: LeakStatus.warn,
          detail: warn,
          advice: 'Pilih proxy yang IP-nya berasal dari negara yang sama '
              'dengan lokasi target.',
        );
      }
      return LeakCheck(
        id: 'geo',
        title: title,
        weight: _wGeo,
        status: LeakStatus.ok,
        detail: 'Halaman membaca posisi target (selisih ${_fmtDistance(dist)}).',
      );
    case 'denied':
      return const LeakCheck(
        id: 'geo',
        title: title,
        weight: _wGeo,
        status: LeakStatus.ok,
        detail: 'Izin lokasi ditolak untuk halaman: posisi asli tidak terbaca.',
      );
  }
  return const LeakCheck(
    id: 'geo',
    title: title,
    weight: _wGeo,
    status: LeakStatus.unknown,
    detail: 'Posisi dari halaman tidak bisa dibaca saat uji.',
    advice: 'Ulangi pemeriksaan.',
  );
}

LeakCheck _checkTimezone(LeakInputs i) {
  const title = 'Zona waktu';
  final p = i.page;
  final e = i.expected;
  if (p == null || p.timezone == null) {
    return const LeakCheck(
      id: 'timezone',
      title: title,
      weight: _wTz,
      status: LeakStatus.unknown,
      detail: 'Zona waktu halaman tidak terbaca.',
    );
  }
  final exp = e.timezone;
  if (exp == null || exp.isEmpty) {
    return LeakCheck(
      id: 'timezone',
      title: title,
      weight: _wTz,
      status: LeakStatus.unknown,
      detail: 'Halaman memakai ${p.timezone}; zona target tidak diketahui.',
    );
  }
  if (p.timezone == exp) {
    final off = e.offsetSeconds;
    if (off != null && p.offsetMinutes != null && p.offsetMinutes != -(off ~/ 60)) {
      return LeakCheck(
        id: 'timezone',
        title: title,
        weight: _wTz,
        status: LeakStatus.warn,
        detail: 'Nama zona cocok ($exp), tetapi offset jam yang dibaca halaman '
            'tidak konsisten dengan zona itu.',
        advice: 'Muat ulang halaman uji; bila tetap, periksa profil identitas.',
      );
    }
    return LeakCheck(
      id: 'timezone',
      title: title,
      weight: _wTz,
      status: LeakStatus.ok,
      detail: 'Halaman melihat $exp, sesuai target.',
    );
  }
  if (i.deviceTimezone != null && p.timezone == i.deviceTimezone) {
    return LeakCheck(
      id: 'timezone',
      title: title,
      weight: _wTz,
      status: LeakStatus.fail,
      detail: 'Halaman melihat zona asli perangkat (${p.timezone}), bukan '
          'target $exp.',
      advice: 'Atur zona waktu di profil identitas atau pilih skenario yang '
          'sesuai lokasi.',
    );
  }
  return LeakCheck(
    id: 'timezone',
    title: title,
    weight: _wTz,
    status: LeakStatus.warn,
    detail: 'Halaman melihat ${p.timezone}, target $exp.',
    advice: 'Samakan zona waktu profil dengan lokasi target.',
  );
}

String _primaryLang(String s) =>
    s.trim().toLowerCase().replaceAll('_', '-').split('-').first;

LeakCheck _checkLanguage(LeakInputs i) {
  const title = 'Bahasa';
  final p = i.page;
  final exp = i.expected.language;
  if (p == null || p.language == null) {
    return const LeakCheck(
      id: 'language',
      title: title,
      weight: _wLang,
      status: LeakStatus.unknown,
      detail: 'Bahasa halaman tidak terbaca.',
    );
  }
  if (exp == null || exp.isEmpty) {
    return LeakCheck(
      id: 'language',
      title: title,
      weight: _wLang,
      status: LeakStatus.unknown,
      detail: 'Halaman memakai ${p.language}; bahasa target tidak diketahui.',
    );
  }
  if (_primaryLang(p.language!) != _primaryLang(exp)) {
    return LeakCheck(
      id: 'language',
      title: title,
      weight: _wLang,
      status: LeakStatus.warn,
      detail: 'Halaman melihat ${p.language}, target $exp.',
      advice: 'Samakan bahasa di profil identitas dengan lokasi target.',
    );
  }
  if (p.languages.isNotEmpty &&
      _primaryLang(p.languages.first) != _primaryLang(p.language!)) {
    return LeakCheck(
      id: 'language',
      title: title,
      weight: _wLang,
      status: LeakStatus.warn,
      detail: 'navigator.language dan navigator.languages tidak konsisten.',
      advice: 'Muat ulang halaman uji; bila tetap, simpan ulang profil.',
    );
  }
  return LeakCheck(
    id: 'language',
    title: title,
    weight: _wLang,
    status: LeakStatus.ok,
    detail: 'Halaman melihat ${p.language}, sesuai target.',
  );
}

// ---------------------------------------------------------------------------
// Laporan yang bisa dibagikan
// ---------------------------------------------------------------------------

String _two(int n) => n.toString().padLeft(2, '0');

/// Teks laporan. Tidak berisi IP utuh, koordinat, URL, host proxy, atau
/// kredensial: semua detail sudah disamarkan saat penilaian.
String buildLeakReportText(LeakReport r, {String appVersion = ''}) {
  final t = r.at;
  final when = '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}';
  final b = StringBuffer()
    ..writeln('WRT — Laporan skor kebocoran${appVersion.isEmpty ? '' : ' (v$appVersion)'}')
    ..writeln('Waktu: $when')
    ..writeln('Skor: ${r.score}/100 (nilai ${r.grade})'
        '${r.capped ? ' — dibatasi karena ada kebocoran berat' : ''}')
    ..writeln();
  for (final c in r.checks) {
    b.writeln('[${leakStatusLabel(c.status)}] ${c.title}: ${c.detail}');
  }
  final adv = r.advice;
  if (adv.isNotEmpty) {
    b
      ..writeln()
      ..writeln('Saran:');
    for (var k = 0; k < adv.length; k++) {
      b.writeln('${k + 1}. ${adv[k]}');
    }
  }
  b
    ..writeln()
    ..writeln('Catatan: IP disamarkan dan koordinat tidak disertakan. DNS '
        'dinilai dari konfigurasi, bukan uji resolver aktif. Skor adalah '
        'indikator, bukan jaminan anonimitas.');
  return b.toString();
}
