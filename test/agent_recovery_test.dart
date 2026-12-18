import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/agent_core.dart';

// Kasusnya sama dengan android/app/src/test/.../AgentPolicyTest.kt (agen Kotlin).
void main() {
  group('susun ulang saat macet', () {
    test('jatah susun ulang tepat agentMaxRecoveries, lalu berhenti', () {
      final r = StallRecovery();
      expect(r.next('macet', ['Ketuk [3]']), isNotNull);
      expect(r.next('macet lagi', ['Ketuk [3]']), isNotNull);
      expect(r.next('macet lagi', const []), isNull);
      expect(r.used, agentMaxRecoveries);
    });

    test('petunjuk menyebut cara yang buntu sekali saja dan menjaga rencana', () {
      final h = buildRecoveryHint(
        'Layar tidak berubah.',
        ['Ketuk [3] OK', 'Ketuk [3] OK', 'Gulir ke bawah'],
        1,
      );
      expect(h, contains('SUSUN ULANG CARA KERJA'));
      expect(h, contains('JANGAN diulang'));
      expect(h, contains('Rencana yang disetujui pengguna tetap berlaku'));
      expect(RegExp(r'Ketuk \[3\]').allMatches(h).length, 1);
      expect(h, isNot(contains('kesempatan terakhir')));
      expect(buildRecoveryHint('x', const [], agentMaxRecoveries),
          contains('kesempatan terakhir'));
    });

    test('hanya empat cara terakhir yang disebut', () {
      final h = buildRecoveryHint('x', [for (var i = 0; i < 9; i++) 'aksi$i'], 1);
      expect(h, isNot(contains('aksi4;')));
      expect(h, contains('aksi8'));
    });
  });

  group('batas langkah yang bisa diperpanjang', () {
    test('diperpanjang hanya selama tugas masih maju, dan hanya sekali', () {
      expect(agentCanExtend([true, true, true, false], 0), isTrue);
      expect(agentCanExtend([false, true, true, true, true], 0), isTrue);
      expect(agentCanExtend([true, false, false, true], 0), isFalse);
      expect(agentCanExtend([true, true, true], 0), isFalse);
      expect(agentCanExtend([true, true, true, true], agentMaxExtensions), isFalse);
    });

    test('Pro mendapat batas dan perpanjangan lebih besar', () {
      expect(agentMaxStepsFor(pro: false), 20);
      expect(agentMaxStepsFor(pro: true), 60);
      expect(agentExtensionFor(pro: false), 10);
      expect(agentExtensionFor(pro: true), 20);
    });
  });

  group('alias nama aksi', () {
    test('nama keliru dipetakan ke aksi resmi', () {
      expect(parseAgentAction('{"action":"write","id":2,"text":"a"}')!['action'], 'type');
      expect(parseAgentAction('{"action":"kembali"}')!['action'], 'back');
      expect(parseAgentAction('{"action":"complete","message":"ok"}')!['action'], 'done');
    });

    test('navigate tetap tidak dipetakan: pindah halaman hanya lewat tautan', () {
      expect(parseAgentAction('{"action":"navigate","url":"https://x"}')!['action'], 'navigate');
      expect(webAgentActions.contains('navigate'), isFalse);
    });
  });
}
