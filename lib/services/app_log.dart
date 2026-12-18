import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'secret_redactor.dart';

enum AppLogLevel { info, warn, error }

class AppLogEntry {
  const AppLogEntry(this.at, this.level, this.area, this.message, {this.hint});
  final DateTime at;
  final AppLogLevel level;
  /// aplikasi | agen | proxy | lokasi | profil | sesi | halaman | kode | shell
  final String area;
  final String message;
  /// Cara memperbaiki. Selalu ada untuk galat dan peringatan.
  final String? hint;

  Map<String, dynamic> toJson() => {
        't': at.toIso8601String(),
        'l': level.name,
        'a': area,
        'm': message,
        if (hint != null) 'h': hint,
      };

  factory AppLogEntry.fromJson(Map<String, dynamic> j) => AppLogEntry(
        DateTime.tryParse('${j['t']}') ?? DateTime.fromMillisecondsSinceEpoch(0),
        AppLogLevel.values.asNameMap()[j['l']] ?? AppLogLevel.info,
        '${j['a'] ?? 'aplikasi'}',
        '${j['m'] ?? ''}',
        hint: j['h'] as String?,
      );
}

/// Cara memperbaiki untuk galat yang sudah dikenal. Null bila tidak ada yang cocok.
/// Urutan penting: pola yang lebih spesifik di atas.
String? fixHintFor(String message) {
  final m = message.toLowerCase();
  if (m.contains('api key') && m.contains('belum')) {
    return 'Isi API key provider terpilih di Pengaturan → Kopilot AI.';
  }
  if (m.contains('(401)') || m.contains('ditolak (401)')) {
    return 'API key ditolak. Periksa atau buat ulang API key di Pengaturan → Kopilot AI.';
  }
  if (m.contains('(402)')) {
    return 'Saldo atau kuota provider habis. Periksa billing provider, lalu coba lagi.';
  }
  if (m.contains('(404)') || m.contains('model tidak ditemukan')) {
    return 'Model tidak ditemukan. Pilih model lain di Pengaturan → Kopilot AI.';
  }
  if (m.contains('(429)')) {
    return 'Terlalu banyak permintaan. Tunggu 1–2 menit, lalu coba lagi.';
  }
  if (m.contains('tidak bisa dihubungi')) {
    return 'Periksa alamat dan port proxy di Manajer Proxy, lalu ketuk "Tes apakah berfungsi".';
  }
  if (m.contains('proxy tidak mengubah ip')) {
    return 'Proxy ini tidak mengubah IP. Pilih proxy lain di Manajer Proxy.';
  }
  if (m.contains('proxy sesi wrt web belum aktif')) {
    return 'Buka WRT Web dulu agar proxy sesi aktif, atau pilih profil tanpa proxy.';
  }
  if (m.contains('ditandai mati')) {
    return 'Tes ulang proxy, perbaiki alamatnya, atau nonaktifkan di Manajer Proxy.';
  }
  if (m.contains('batas waktu') || m.contains('timeout') || m.contains('timed out')) {
    return 'Koneksi lambat atau terputus. Periksa jaringan, lalu coba lagi.';
  }
  if (m.contains('daftar aplikasi')) {
    return 'Beri izin akses daftar aplikasi di pengaturan Android, lalu ketuk muat ulang.';
  }
  if (m.contains('halaman belum bisa dibaca')) {
    return 'Tunggu halaman selesai dimuat, lalu ulangi.';
  }
  if (m.contains('bukan cadangan') || m.contains('format json') || m.contains('field profiles')) {
    return 'Pastikan teks yang ditempel adalah cadangan WRT yang utuh, lalu coba lagi.';
  }
  if (m.contains('belum ada yang disalin')) {
    return 'Salin teks cadangan dulu, lalu coba lagi.';
  }
  if (m.contains('tidak berformat usulan') || m.contains('jawaban ai tidak')) {
    return 'Coba lagi, atau tulis permintaan yang lebih singkat dan jelas.';
  }
  if (m.contains('membalas') || m.contains('layanan') && m.contains('bermasalah')) {
    return 'Periksa endpoint dan koneksi provider terpilih, lalu coba lagi.';
  }
  if (m.contains('gagal memuat data')) {
    return 'Muat ulang layar. Bila terus berulang, tutup lalu buka lagi aplikasi.';
  }
  return null;
}

String _hintOr(String message) =>
    fixHintFor(message) ??
    'Coba ulangi. Bila tetap gagal, buka Pengaturan dan periksa bagian yang terkait.';

String _cut(String s, int n) => s.length > n ? '${s.substring(0, n)}…' : s;

/// Log aktivitas aplikasi, disimpan lokal. Maksimal [kAppLogMax] entri, terbaru dulu.
/// Pesan disamarkan dengan SecretRedactor sebelum disimpan.
const kAppLogMax = 300;
const _kKey = 'wrt_app_log';

class AppLog {
  AppLog._();
  static Future<void> _chain = Future.value();

  static Future<void> add(AppLogLevel level, String area, String message, {String? hint}) {
    final safe = SecretRedactor.redactValue(message.replaceAll(RegExp(r'\s+'), ' ').trim());
    final text = _cut(safe, 240);
    final entry = AppLogEntry(
      DateTime.now(),
      level,
      area,
      text,
      hint: hint ?? (level == AppLogLevel.info ? null : _hintOr(text)),
    );
    // Tulis berurutan agar dua pesan yang cepat tidak saling menimpa.
    _chain = _chain.then((_) => _write(entry)).catchError((_) {});
    return _chain;
  }

  static Future<void> _write(AppLogEntry e) async {
    final p = await SharedPreferences.getInstance();
    final old = p.getStringList(_kKey) ?? [];
    await p.setStringList(_kKey, [jsonEncode(e.toJson()), ...old].take(kAppLogMax).toList());
  }

  static Future<List<AppLogEntry>> load() async {
    final p = await SharedPreferences.getInstance();
    final out = <AppLogEntry>[];
    for (final s in p.getStringList(_kKey) ?? const <String>[]) {
      try {
        out.add(AppLogEntry.fromJson(jsonDecode(s) as Map<String, dynamic>));
      } catch (_) {}
    }
    return out;
  }

  static Future<void> clear() {
    _chain = _chain.then((_) async {
      final p = await SharedPreferences.getInstance();
      await p.remove(_kKey);
    }).catchError((_) {});
    return _chain;
  }
}

/// Satu entri log kode/shell (format addCodeLog). Null bila formatnya tidak dikenal.
/// Format: "<waktu> · <verdict>\n<url>\n<kode>\n→ <hasil>".
AppLogEntry? parseCodeLogEntry(String raw) {
  final lines = raw.split('\n');
  final head = lines.first.split(' · ');
  final at = DateTime.tryParse(head.first.trim());
  if (at == null) return null;
  final verdict = head.skip(1).join(' · ');
  final url = lines.length > 1 ? lines[1] : '';
  final resultIdx = lines.indexWhere((l) => l.startsWith('→ '));
  final codeEnd = resultIdx > 2 ? resultIdx : lines.length;
  final code = lines.length > 2 ? lines.sublist(2, codeEnd).join(' ') : '';
  final result = resultIdx >= 0 ? lines[resultIdx].substring(2) : '';
  final isError = result.startsWith('Galat') || result.startsWith('Batas');
  final level = isError ? AppLogLevel.error : AppLogLevel.info;
  return AppLogEntry(
    at,
    level,
    url == 'shell' ? 'shell' : 'kode',
    '$verdict · ${_cut(code.trim(), 120)} → ${_cut(result, 160)}',
    hint: isError ? _hintOr(result) : null,
  );
}
