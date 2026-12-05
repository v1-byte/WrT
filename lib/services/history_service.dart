import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/url_history.dart';

class HistoryService {
  static const _key = 'wrt_url_history';
  static const _maxEntries = 100;
  final _uuid = const Uuid();

  Future<List<UrlHistoryEntry>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_key) ?? [];
    final list = raw.map((s) => UrlHistoryEntry.fromJsonString(s)).toList();
    list.sort((a, b) => b.visitedAt.compareTo(a.visitedAt));
    return list;
  }

  Future<void> _save(List<UrlHistoryEntry> list) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = list.take(_maxEntries).toList();
    await prefs.setStringList(
      _key,
      trimmed.map((e) => e.toJsonString()).toList(),
    );
  }

  Future<UrlHistoryEntry> add({
    required String url,
    String? title,
    String? profileId,
  }) async {
    final list = await load();
    // Update jika URL sama (pindah ke atas)
    final existing = list.indexWhere((e) => e.url == url);
    UrlHistoryEntry entry;
    if (existing >= 0) {
      entry = list[existing].copyWith(
        visitedAt: DateTime.now(),
        title: title ?? list[existing].title,
        profileId: profileId ?? list[existing].profileId,
      );
      list.removeAt(existing);
    } else {
      entry = UrlHistoryEntry(
        id: _uuid.v4(),
        url: url,
        title: title,
        visitedAt: DateTime.now(),
        profileId: profileId,
      );
    }
    list.insert(0, entry);
    await _save(list);
    return entry;
  }

  Future<void> toggleFavorite(String id) async {
    final list = await load();
    final idx = list.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    list[idx] = list[idx].copyWith(isFavorite: !list[idx].isFavorite);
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

  Future<List<UrlHistoryEntry>> favorites() async {
    final list = await load();
    return list.where((e) => e.isFavorite).toList();
  }
}
