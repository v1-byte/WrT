import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wrt_flutter/services/code_proposal.dart';

void main() {
  test('label risiko', () {
    expect(scanRisk('const t = document.title; return t;'), CodeRisk.hijau);
    expect(scanRisk("document.body.style.color = 'red';"), CodeRisk.kuning);
    expect(scanRisk('return fetch("/a");'), CodeRisk.merah);
    expect(scanRisk('return document.cookie;'), CodeRisk.merah);
  });

  test('pemindai mempertahankan temuan per baris pada LF dan CRLF', () {
    const code = 'const x = 1;\r\ndocument.title = "x";\r\nfetch("/a");';
    final findings = findRisks(code);
    expect(findings.any((f) => f.line == 1), isFalse);
    expect(findings.any((f) => f.line == 2 && f.level == CodeRisk.kuning), isTrue);
    expect(findings.any((f) => f.line == 3 && f.level == CodeRisk.merah), isTrue);
    expect(findings.where((f) => f.line == 2).every((f) => !f.text.contains('\r')), isTrue);
  });

  test('log usulan menyamarkan kode dan hasil serta membuang query URL', () async {
    SharedPreferences.setMockInitialValues({});
    await addCodeLog(
      'https://example.test/reset-password/Ab12Cd34Ef56Gh78?session=secret',
      'const token = "Bearer abcdefghijklmnop";',
      'disetujui',
      'sk-abcdefghijklmnopqrstuvwx',
    );
    final entries = await readCodeLog();
    expect(entries, hasLength(1));
    expect(entries.single, contains('[redacted]'));
    expect(entries.single, contains('[redacted:token]'));
    expect(entries.single, isNot(contains('session=secret')));
    expect(entries.single, isNot(contains('Ab12Cd34Ef56Gh78')));
    expect(entries.single, isNot(contains('abcdefghijklmnop')));
  });

  test('ringkasan HAR membuang kueri', () {
    final s = harSummary([
      {
        'request': {'method': 'GET', 'url': 'https://a.test/x?token=abc'},
        'response': {'status': 200},
      }
    ]);
    expect(s, contains('https://a.test/x'));
    expect(s, isNot(contains('abc')));
  });

  test('label AI tidak bisa menurunkan risiko', () {
    final p = parseProposal('{"code":"return fetch(1)","risk":"hijau"}')!;
    expect(p.risk, CodeRisk.merah);
  });
}
