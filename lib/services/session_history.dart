import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'leak_check.dart';
import 'network_diagnostics.dart' show maskIp;

/// Riwayat sesi LOKAL. Hanya data yang aman: IP disamarkan, koordinat
/// dibulatkan (~1 km), tanpa URL, host proxy, kredensial, nama perangkat,
/// email, atau nama profil. Semua pembersihan terjadi di [SessionRecord.safe]
/// sehingga tidak ada jalur yang menyimpan data mentah.

enum SessionKind { web, mock, check }

String sessionKindLabel(SessionKind k) => switch (k) {
      SessionKind.web => 'WRT Web',
      SessionKind.mock => 'Lokasi tiruan',
      SessionKind.check => 'Skor kebocoran',
    };

/// Koordinat dibulatkan ke 2 desimal (~1,1 km).
double roundCoord(double v) => (v * 100).roundToDouble() / 100;

class SessionRecord {
  final String id;
  final SessionKind kind;
  final DateTime startedAt;
  final DateTime? endedAt;

  /// IP keluar yang SUDAH disamarkan (mis. 203.0.113.x).
  final String? exitIp;
  final String? country;
  final double? lat; // dibulatkan
  final double? lng;
  final bool proxyUsed;

  /// http | https | socks5 (tanpa host).
  final String? proxyScheme;
  final int? score;
  final String? grade;

  /// id pemeriksaan -> ok|warn|fail|unknown
  final Map<String, String> checks;
  final String? note;

  const SessionRecord({
    required this.id,
    required this.kind,
    required this.startedAt,
    this.endedAt,
    this.exitIp,
    this.country,
    this.lat,
    this.lng,
    this.proxyUsed = false,
    this.proxyScheme,
    this.score,
    this.grade,
    this.checks = const {},
    this.note,
  });

  /// Pembuat yang menegakkan aturan privasi: IP apa pun disamarkan (aman
  /// dipanggil dengan IP yang sudah disamarkan), koordinat dibulatkan,
  /// catatan dipangkas dan dibersihkan dari URL / alamat IP.
  factory SessionRecord.safe({
    required String id,
    required SessionKind kind,
    required DateTime startedAt,
    DateTime? endedAt,
    String? exitIp,
    String? country,
    double? lat,
    double? lng,
    bool proxyUsed = false,
    String? proxyScheme,
    int? score,
    String? grade,
    Map<String, String> checks = const {},
    String? note,
  }) {
    final scheme = (proxyScheme ?? '').toLowerCase();
    return SessionRecord(
      id: id,
      kind: kind,
      startedAt: startedAt,
      endedAt: endedAt,
      exitIp: (exitIp == null || exitIp.isEmpty) ? null : _maskOnce(exitIp),
      country: (country == null || country.isEmpty) ? null : country.toUpperCase(),
      lat: lat == null ? null : roundCoord(lat),
      lng: lng == null ? null : roundCoord(lng),
      proxyUsed: proxyUsed,
      proxyScheme: const {'http', 'https', 'socks5'}.contains(scheme) ? scheme : null,
      score: score?.clamp(0, 100),
      grade: (grade ?? '').length == 1 ? grade : null,
      checks: {
        for (final e in checks.entries)
          if (const {'ok', 'warn', 'fail', 'unknown'}.contains(e.value)) e.key: e.value
      },
      note: _cleanNote(note),
    );
  }

  SessionRecord copyWith({DateTime? endedAt}) => SessionRecord(
        id: id,
        kind: kind,
        startedAt: startedAt,
        endedAt: endedAt ?? this.endedAt,
        exitIp: exitIp,
        country: country,
        lat: lat,
        lng: lng,
        proxyUsed: proxyUsed,
        proxyScheme: proxyScheme,
        score: score,
        grade: grade,
        checks: checks,
        note: note,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'startedAt': startedAt.toIso8601String(),
        if (endedAt != null) 'endedAt': endedAt!.toIso8601String(),
        if (exitIp != null) 'exitIp': exitIp,
        if (country != null) 'country': country,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        'proxyUsed': proxyUsed,
        if (proxyScheme != null) 'proxyScheme': proxyScheme,
        if (score != null) 'score': score,
        if (grade != null) 'grade': grade,
        if (checks.isNotEmpty) 'checks': checks,
        if (note != null) 'note': note,
      };

  /// Membaca JSON apa pun lewat [SessionRecord.safe], jadi data lama atau
  /// hasil impor yang tidak bersih tetap dibersihkan.
  factory SessionRecord.fromJson(Map<String, dynamic> j) {
    final kind = SessionKind.values.firstWhere(
      (k) => k.name == j['kind'],
      orElse: () => SessionKind.check,
    );
    return SessionRecord.safe(
      id: j['id'] is String ? j['id'] as String : const Uuid().v4(),
      kind: kind,
      startedAt: DateTime.tryParse('${j['startedAt']}') ?? DateTime.fromMillisecondsSinceEpoch(0),
      endedAt: j['endedAt'] == null ? null : DateTime.tryParse('${j['endedAt']}'),
      exitIp: j['exitIp'] as String?,
      country: j['country'] as String?,
      lat: (j['lat'] as num?)?.toDouble(),
      lng: (j['lng'] as num?)?.toDouble(),
      proxyUsed: j['proxyUsed'] == true,
      proxyScheme: j['proxyScheme'] as String?,
      score: (j['score'] as num?)?.toInt(),
      grade: j['grade'] as String?,
      checks: j['checks'] is Map
          ? {for (final e in (j['checks'] as Map).entries) '${e.key}': '${e.value}'}
          : const {},
      note: j['note'] as String?,
    );
  }

  /// Dari laporan skor kebocoran.
  factory SessionRecord.fromLeak(
    LeakReport r, {
    required String id,
    String? exitIp,
    String? country,
    double? lat,
    double? lng,
    bool proxyUsed = false,
    String? proxyScheme,
  }) =>
      SessionRecord.safe(
        id: id,
        kind: SessionKind.check,
        startedAt: r.at,
        endedAt: r.at,
        exitIp: exitIp,
        country: country,
        lat: lat,
        lng: lng,
        proxyUsed: proxyUsed,
        proxyScheme: proxyScheme,
        score: r.score,
        grade: r.grade,
        checks: {for (final c in r.checks) c.id: c.status.name},
      );

  Duration? get duration => endedAt?.difference(startedAt);
}

/// IP yang sudah berakhiran `.x` / `::x` tidak disamarkan dua kali.
String _maskOnce(String ip) =>
    (ip.endsWith('.x') || ip.endsWith('::x')) ? ip : maskIp(ip.trim());

final _urlRe = RegExp(r'https?://\S+', caseSensitive: false);
final _ipRe = RegExp(r'\b\d{1,3}(?:\.\d{1,3}){3}\b');

String? _cleanNote(String? n) {
  if (n == null) return null;
  var t = n.replaceAll(_urlRe, '[url]').replaceAll(_ipRe, '[ip]').trim();
  if (t.isEmpty) return null;
  if (t.length > 160) t = t.substring(0, 160);
  return t;
}

/// Penyimpanan di SharedPreferences (satu daftar JSON, terbaru di depan).
class SessionHistoryService {
  static const _key = 'wrt_session_log_v1';
  static const maxEntries = 200;

  Future<List<SessionRecord>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_key) ?? const [];
    final out = <SessionRecord>[];
    for (final s in raw) {
      try {
        final j = jsonDecode(s);
        if (j is Map) out.add(SessionRecord.fromJson(Map<String, dynamic>.from(j)));
      } catch (_) {}
    }
    out.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return out;
  }

  Future<void> _save(List<SessionRecord> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _key,
      list.take(maxEntries).map((e) => jsonEncode(e.toJson())).toList(),
    );
  }

  Future<void> add(SessionRecord r) async {
    final list = await load();
    list.removeWhere((e) => e.id == r.id);
    list.insert(0, r);
    await _save(list);
  }

  Future<void> end(String id, DateTime at) async {
    final list = await load();
    final i = list.indexWhere((e) => e.id == id);
    if (i < 0) return;
    list[i] = list[i].copyWith(endedAt: at);
    await _save(list);
  }

  Future<void> remove(String id) async {
    final list = await load();
    list.removeWhere((e) => e.id == id);
    await _save(list);
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}

// ---------------------------------------------------------------------------
// Ekspor
// ---------------------------------------------------------------------------

String exportSessionsJson(List<SessionRecord> list, {String appVersion = ''}) =>
    const JsonEncoder.withIndent('  ').convert({
      'wrt_sessions_version': 1,
      if (appVersion.isNotEmpty) 'app_version': appVersion,
      'exported_at': DateTime.now().toIso8601String(),
      'note': 'IP disamarkan, koordinat dibulatkan ~1 km, tanpa URL / proxy / kredensial.',
      'sessions': [for (final r in list) r.toJson()],
    });

String _csvCell(String? v) {
  var s = v ?? '';
  // Spreadsheet applications may evaluate cells beginning with formula
  // operators. Prefix an apostrophe (before any whitespace) to force text.
  if (RegExp(r'^[\s\x00-\x1f]*[=+\-@]').hasMatch(s)) s = "'$s";
  if (s.contains(',') || s.contains('"') || s.contains('\n')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

String exportSessionsCsv(List<SessionRecord> list) {
  const head = [
    'mulai', 'selesai', 'jenis', 'ip_keluar', 'negara', 'lat', 'lng',
    'proxy', 'skema_proxy', 'skor', 'nilai', 'hasil', 'catatan',
  ];
  final b = StringBuffer()..writeln(head.join(','));
  for (final r in list) {
    b.writeln([
      r.startedAt.toIso8601String(),
      r.endedAt?.toIso8601String(),
      sessionKindLabel(r.kind),
      r.exitIp,
      r.country,
      r.lat?.toStringAsFixed(2),
      r.lng?.toStringAsFixed(2),
      r.proxyUsed ? 'ya' : 'tidak',
      r.proxyScheme,
      r.score?.toString(),
      r.grade,
      r.checks.entries.map((e) => '${e.key}:${e.value}').join(' '),
      r.note,
    ].map(_csvCell).join(','));
  }
  return b.toString();
}

/// Perbandingan dua pemeriksaan kebocoran: [now] dibanding [prev].
/// Berisi arah skor dan pemeriksaan (IP, WebRTC, dst.) yang statusnya berubah.
String compareLeakChecks(
  SessionRecord now,
  SessionRecord prev,
  Map<String, String> titles,
) {
  final delta = (now.score ?? 0) - (prev.score ?? 0);
  final changes = <String>[
    for (final k in now.checks.keys)
      if (prev.checks[k] != null && prev.checks[k] != now.checks[k])
        '${titles[k] ?? k}: ${prev.checks[k]} → ${now.checks[k]}',
  ];
  final score = delta == 0 ? 'sama' : delta > 0 ? 'naik $delta' : 'turun ${-delta}';
  return 'Dibanding sebelumnya: skor $score'
      '${changes.isEmpty ? '' : '. Berubah: ${changes.join(', ')}'}';
}
