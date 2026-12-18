import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/web_agent.dart';

void main() {
  test('ringkasan menghitung berhasil, dilewati, dan gagal', () {
    final s = buildAgentSummary(
      task: 'Cari promo',
      outcome: 'Selesai',
      doneMessage: 'Promo ditemukan.',
      steps: const [
        AgentStepLog(1, 'Ketuk [3] Promo', 'diketuk', ok: true),
        AgentStepLog(2, 'Isi [5] Email', 'dilewati', ok: false),
        AgentStepLog(3, 'Ketuk [9] Beli', 'gagal: nomor tidak ada di halaman', ok: false),
      ],
    );
    expect(s.startsWith(agentSummaryTitle), isTrue);
    expect(s, contains('Langkah: 3 (1 berhasil, 1 dilewati, 1 gagal)'));
    expect(s, contains('1. Ketuk [3] Promo → diketuk'));
    expect(s, contains('Catatan: Promo ditemukan.'));
    expect(s, contains('Hasil: Selesai'));
  });

  test('langkah berlebih dipotong dari awal, bukan dari akhir', () {
    final steps = [
      for (var i = 1; i <= 35; i++) AgentStepLog(i, 'Gulir ke bawah', 'ok', ok: true),
    ];
    final s = buildAgentSummary(task: 't', steps: steps, outcome: 'Batas');
    expect(s, contains('5 langkah awal disembunyikan'));
    expect(s, contains('35. Gulir ke bawah'));
    expect(s, isNot(contains('\n1. Gulir ke bawah')));
  });

  test('baris langkah tidak memuat baris baru dari teks ↳ alasan', () {
    final s = buildAgentSummary(
      task: 't',
      outcome: 'x',
      steps: const [
        AgentStepLog(1, 'Ketuk [1] Login\n↳ untuk masuk', 'ok', ok: true, risky: true),
      ],
    );
    final stepLine = s.split('\n').firstWhere((l) => l.startsWith('1. '));
    expect(stepLine, contains('Ketuk [1] Login ↳ untuk masuk'));
    expect(stepLine, contains('⚠'));
  });

  test('heuristik kegagalan hasil aksi', () {
    expect(looksFailed('Gagal mengetuk'), isTrue);
    expect(looksFailed('galat: timeout'), isTrue);
    expect(looksFailed('Diketuk'), isFalse);
  });
}
