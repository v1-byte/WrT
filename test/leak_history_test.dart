import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/session_history.dart';

SessionRecord _rec(int score, Map<String, String> checks) => SessionRecord(
      id: 'x$score',
      kind: SessionKind.check,
      startedAt: DateTime(2026, 12, 1),
      score: score,
      grade: 'B',
      checks: checks,
    );

void main() {
  const titles = {'ip': 'IP', 'webrtc': 'WebRTC'};

  test('perbandingan menyebut arah skor dan pemeriksaan yang berubah', () {
    final now = _rec(40, {'ip': 'fail', 'webrtc': 'ok'});
    final prev = _rec(70, {'ip': 'ok', 'webrtc': 'ok'});
    final s = compareLeakChecks(now, prev, titles);
    expect(s, contains('turun 30'));
    expect(s, contains('IP: ok → fail'));
    expect(s, isNot(contains('WebRTC')));
  });

  test('skor sama dan tanpa perubahan', () {
    final s = compareLeakChecks(
        _rec(70, {'ip': 'ok'}), _rec(70, {'ip': 'ok'}), titles);
    expect(s, 'Dibanding sebelumnya: skor sama');
  });

  test('kenaikan skor', () {
    final s = compareLeakChecks(_rec(90, {}), _rec(60, {}), titles);
    expect(s, contains('naik 30'));
  });
}
