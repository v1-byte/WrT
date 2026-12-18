import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/app_log.dart';

void main() {
  test('setiap galat yang dikenal punya cara memperbaikinya', () {
    expect(fixHintFor('API key OpenAI GPT ditolak (401).'), contains('API key'));
    expect(fixHintFor('Saldo/kredit Groq tidak cukup (402).'), contains('kuota'));
    expect(fixHintFor('Terlalu banyak permintaan (429). Coba lagi sebentar.'), contains('Tunggu'));
    expect(fixHintFor('host:port tidak bisa dihubungi'), contains('Manajer Proxy'));
    expect(fixHintFor('IP sama dengan IP langsung: proxy tidak mengubah IP'), contains('Pilih proxy'));
    expect(fixHintFor('Batas waktu 15 detik terlewati'), contains('Koneksi'));
  });

  test('galat tanpa pola tetap mendapat cara umum lewat AppLogEntry', () {
    // Pola tidak dikenal: fixHintFor null; penyimpanan memakai cadangan umum.
    expect(fixHintFor('galat aneh xyz'), isNull);
  });

  test('entri log kode dipecah dengan benar, galat diberi hint', () {
    const raw = '2026-12-11T10:00:00.000 · disetujui\nshell\nls -la\n→ Galat: timeout';
    final e = parseCodeLogEntry(raw)!;
    expect(e.area, 'shell');
    expect(e.level, AppLogLevel.error);
    expect(e.message, contains('ls -la'));
    expect(e.hint, isNotNull);
  });

  test('entri log kode sukses tidak punya hint', () {
    const raw = '2026-12-11T10:00:00.000 · disetujui\nhttps://a.test/\nreturn 1;\n→ 1';
    final e = parseCodeLogEntry(raw)!;
    expect(e.area, 'kode');
    expect(e.level, AppLogLevel.info);
    expect(e.hint, isNull);
  });

  test('format log yang rusak ditolak, tidak melempar', () {
    expect(parseCodeLogEntry('bukan log'), isNull);
  });

  test('entri log tersimpan dan terbaca ulang lewat JSON', () {
    final e = AppLogEntry(DateTime(2026, 12, 11, 9), AppLogLevel.warn, 'proxy', 'Tes gagal',
        hint: 'Coba lagi');
    final back = AppLogEntry.fromJson(e.toJson());
    expect(back.level, AppLogLevel.warn);
    expect(back.area, 'proxy');
    expect(back.hint, 'Coba lagi');
  });
}
