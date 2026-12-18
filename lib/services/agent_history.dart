import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Satu tugas agen yang sudah berhenti atau selesai, untuk riwayat di Kopilot.
class AgentHistoryItem {
  const AgentHistoryItem({
    required this.task,
    required this.startedMs,
    required this.endedMs,
    required this.status,
    required this.steps,
    required this.log,
  });

  final String task;
  final int startedMs;
  final int endedMs;

  /// selesai | dihentikan | tanya | dilewati | diblokir | gagal | berhenti
  final String status;
  final int steps;
  final String log;

  Map<String, dynamic> toJson() => {
        'task': task,
        'start': startedMs,
        'end': endedMs,
        'status': status,
        'steps': steps,
        'log': log,
      };

  /// Toleran: entri yang rusak dikembalikan null, bukan melempar galat.
  static AgentHistoryItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final task = raw['task'];
    final start = raw['start'];
    if (task is! String || start is! num) return null;
    final end = raw['end'];
    final status = raw['status'];
    final steps = raw['steps'];
    final log = raw['log'];
    return AgentHistoryItem(
      task: task,
      startedMs: start.toInt(),
      endedMs: end is num ? end.toInt() : start.toInt(),
      status: status is String ? status : 'berhenti',
      steps: steps is num ? steps.toInt() : 0,
      log: log is String ? log : '',
    );
  }
}

/// Riwayat tugas agen Web. Disimpan di perangkat tanpa kunci API.
/// Maks [maxItems] tugas terakhir; log tiap tugas dipotong ke [maxLogChars].
class AgentHistory {
  AgentHistory._();

  static const String key = 'wrt_agent_history_v1';
  static const int maxItems = 30;
  static const int maxLogChars = 4000;

  /// Dekode riwayat (urut tersimpan: lama ke baru). Data null/rusak menjadi kosong.
  static List<AgentHistoryItem> decode(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [
        for (final e in list)
          if (AgentHistoryItem.fromJson(e) case final item?) item,
      ];
    } catch (_) {
      return const [];
    }
  }

  static String encode(List<AgentHistoryItem> items) =>
      jsonEncode([for (final i in items) i.toJson()]);

  /// Tambah satu tugas di akhir daftar; yang tertua dibuang bila melewati [maxItems].
  static List<AgentHistoryItem> appendTo(
      List<AgentHistoryItem> items, AgentHistoryItem item) {
    final log = item.log.length > maxLogChars
        ? item.log.substring(0, maxLogChars)
        : item.log;
    final next = [
      ...items,
      AgentHistoryItem(
        task: item.task,
        startedMs: item.startedMs,
        endedMs: item.endedMs,
        status: item.status,
        steps: item.steps,
        log: log,
      ),
    ];
    return next.length > maxItems
        ? next.sublist(next.length - maxItems)
        : next;
  }

  /// Status dari pesan akhir agen (awalan emoji), seperti di [WebAgentRunner._end].
  static String statusFor(String? endNote) {
    final m = endNote ?? '';
    if (m.startsWith('✅')) return 'selesai';
    if (m.startsWith('⏹')) return 'dihentikan';
    if (m.startsWith('❓')) return 'tanya';
    if (m.startsWith('⏭')) return 'dilewati';
    if (m.startsWith('🚫')) return 'diblokir';
    if (m.startsWith('⚠')) return 'gagal';
    return 'berhenti';
  }

  static Future<List<AgentHistoryItem>> load() async {
    final p = await SharedPreferences.getInstance();
    return decode(p.getString(key));
  }

  static Future<void> append(AgentHistoryItem item) async {
    final p = await SharedPreferences.getInstance();
    final next = appendTo(decode(p.getString(key)), item);
    await p.setString(key, encode(next));
  }

  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(key);
  }
}
