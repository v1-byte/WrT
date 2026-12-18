import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/agent_history.dart';

AgentHistoryItem _item(String task, {int steps = 1, String status = 'selesai'}) =>
    AgentHistoryItem(
      task: task,
      startedMs: 1000,
      endedMs: 2000,
      status: status,
      steps: steps,
      log: 'log $task',
    );

void main() {
  test('encode lalu decode mengembalikan isi yang sama', () {
    final raw = AgentHistory.encode([_item('a'), _item('b', steps: 3, status: 'gagal')]);
    final back = AgentHistory.decode(raw);
    expect(back.length, 2);
    expect(back[0].log, 'log a');
    expect(back[1].task, 'b');
    expect(back[1].steps, 3);
    expect(back[1].status, 'gagal');
  });

  test('data rusak dan entri rusak dilewati tanpa melempar galat', () {
    expect(AgentHistory.decode(null), isEmpty);
    expect(AgentHistory.decode('bukan json'), isEmpty);
    expect(AgentHistory.decode('{"a":1}'), isEmpty);
    final back = AgentHistory.decode('[{"task":"ok","start":5},{"start":"x"},42]');
    expect(back.map((e) => e.task), ['ok']);
    expect(back.first.status, 'berhenti');
    expect(back.first.steps, 0);
  });

  test('riwayat dibatasi maxItems dan membuang yang tertua', () {
    var items = <AgentHistoryItem>[];
    for (var i = 0; i < AgentHistory.maxItems + 5; i++) {
      items = AgentHistory.appendTo(items, _item('t$i'));
    }
    expect(items.length, AgentHistory.maxItems);
    expect(items.first.task, 't5');
    expect(items.last.task, 't${AgentHistory.maxItems + 4}');
  });

  test('log panjang dipotong ke maxLogChars', () {
    final long = AgentHistoryItem(
      task: 'x',
      startedMs: 1,
      endedMs: 2,
      status: 'selesai',
      steps: 0,
      log: 'a' * (AgentHistory.maxLogChars + 500),
    );
    final items = AgentHistory.appendTo(const [], long);
    expect(items.single.log.length, AgentHistory.maxLogChars);
  });

  test('status diturunkan dari pesan akhir agen', () {
    expect(AgentHistory.statusFor('✅ Selesai.'), 'selesai');
    expect(AgentHistory.statusFor('⏹ Agen dihentikan.'), 'dihentikan');
    expect(AgentHistory.statusFor('❓ Butuh info'), 'tanya');
    expect(AgentHistory.statusFor('⏭ Dilewati.'), 'dilewati');
    expect(AgentHistory.statusFor('⚠ AI tidak memberi aksi'), 'gagal');
    expect(AgentHistory.statusFor('🔁 Agen berputar'), 'berhenti');
    expect(AgentHistory.statusFor(null), 'berhenti');
  });
}
