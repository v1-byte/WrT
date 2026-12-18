import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/apk_reader.dart';
import 'package:wrt_flutter/services/code_proposal.dart';
import 'package:wrt_flutter/services/shell_sandbox.dart';

void main() {
  test('temuan risiko per baris dengan alasan', () {
    const code = 'const t = 1;\ndocument.body.style.color = "red";\nreturn fetch("/a");';
    final f = findRisks(code);
    expect(f.any((x) => x.line == 1), isFalse, reason: 'deklarasi const tidak dihitung');
    expect(f.any((x) => x.line == 2 && x.level == CodeRisk.kuning), isTrue);
    expect(f.any((x) => x.line == 3 && x.level == CodeRisk.merah), isTrue);
    expect(f.firstWhere((x) => x.line == 3).reason, contains('jaringan'));
  });

  test('scanRisk tetap sama dengan temuan terberat', () {
    expect(scanRisk('return 1;'), CodeRisk.hijau);
    expect(scanRisk('x = 2;'), CodeRisk.kuning);
    expect(scanRisk('x = 2;\nfetch(u);'), CodeRisk.merah);
  });

  test('tingkat izin', () {
    expect(permLevel('android.permission.CAMERA'), 2);
    expect(permLevel('android.permission.POST_NOTIFICATIONS'), 1);
    expect(permLevel('android.permission.INTERNET'), 0);
  });

  test('pecah balasan dengan blok kode', () {
    final parts = splitFenced('Halo\n```js\nreturn 1;\n```\nSelesai');
    expect(parts.length, 3);
    expect(parts[0], (false, 'Halo\n'));
    expect(parts[1], (true, 'return 1;'));
    expect(parts[2], (false, '\nSelesai'));
  });

  test('contoh perintah sandbox semuanya lolos pemeriksaan', () {
    for (final (_, cmd) in sandboxExamples) {
      expect(checkCommand(cmd), isNull, reason: cmd);
    }
  });

  test('parse entri riwayat shell', () {
    final (t, v, c) = parseShellHistory('2026-12-11T10:00:00|disetujui|ls -la');
    expect(t, '2026-12-11T10:00:00');
    expect(v, 'disetujui');
    expect(c, 'ls -la');
  });
}
