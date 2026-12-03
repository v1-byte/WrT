import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/saved_location.dart';

class GeoResult {
  final String name;
  final double lat;
  final double lng;
  const GeoResult(this.name, this.lat, this.lng);
}

/// Penyimpanan lokasi custom, lokasi aktif, parser koordinat, dan pencarian tempat.
class LocationService {
  static const _keySaved = 'wrt_saved_locations';
  static const _keyActive = 'wrt_active_location';
  final _uuid = const Uuid();

  // ---------- Tersimpan ----------
  Future<List<SavedLocation>> loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_keySaved) ?? [];
    final out = <SavedLocation>[];
    for (final s in raw) {
      try {
        out.add(SavedLocation.fromJsonString(s));
      } catch (_) {}
    }
    return out;
  }

  Future<void> _saveAll(List<SavedLocation> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _keySaved,
      list.map((e) => e.toJsonString()).toList(),
    );
  }

  Future<SavedLocation> add(String name, double lat, double lng) async {
    final all = await loadSaved();
    final item = SavedLocation(
      id: _uuid.v4(),
      name: name.trim().isEmpty ? 'Lokasi saya' : name.trim(),
      lat: lat,
      lng: lng,
    );
    all.add(item);
    await _saveAll(all);
    return item;
  }

  Future<void> remove(String id) async {
    final all = await loadSaved();
    all.removeWhere((e) => e.id == id);
    await _saveAll(all);
  }

  // ---------- Lokasi aktif ----------
  Future<ActiveLocation?> loadActive() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyActive);
    if (raw == null) return null;
    try {
      return ActiveLocation.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveActive(ActiveLocation? a) async {
    final prefs = await SharedPreferences.getInstance();
    if (a == null) {
      await prefs.remove(_keyActive);
    } else {
      await prefs.setString(_keyActive, jsonEncode(a.toJson()));
    }
  }

  // ---------- Validasi & parsing ----------
  static bool validCoord(double lat, double lng) =>
      lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;

  /// Mengerti: "-6.2, 106.8", "-6.2 106.8", tautan Google Maps (@lat,lng /
  /// q=lat,lng / !3dlat!4dlng), dan "geo:lat,lng". Mengembalikan null jika gagal.
  static (double, double)? parseCoordinates(String input) {
    var t = input.trim();
    try {
      t = Uri.decodeFull(t);
    } catch (_) {}
    if (t.isEmpty) return null;
    final n = r'(-?\d{1,3}(?:\.\d+)?)';
    final patterns = <RegExp>[
      RegExp('!3d$n!4d$n'),
      RegExp('@$n,\\s*$n'),
      RegExp('[?&](?:q|ll|query|destination)=$n,\\s*$n'),
      RegExp('geo:$n,\\s*$n'),
      RegExp('^$n\\s*[,;\\s]\\s*$n\$'),
    ];
    for (final re in patterns) {
      final m = re.firstMatch(t);
      if (m == null) continue;
      final la = double.tryParse(m.group(1)!);
      final ln = double.tryParse(m.group(2)!);
      if (la != null && ln != null && validCoord(la, ln)) return (la, ln);
    }
    return null;
  }

  // ---------- Cari tempat (OpenStreetMap Nominatim) ----------
  Future<List<GeoResult>> search(String query) async {
    final q = query.trim();
    if (q.length < 3) return [];
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': q,
        'format': 'jsonv2',
        'limit': '6',
        'accept-language': 'id',
      });
      final req = await client.getUrl(uri);
      req.headers.set('User-Agent', 'WRT/1.7 (location search)');
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        throw HttpException('Server pencarian membalas ${res.statusCode}');
      }
      final body = await res.transform(utf8.decoder).join();
      final list = jsonDecode(body);
      if (list is! List) return [];
      final out = <GeoResult>[];
      for (final e in list) {
        if (e is! Map) continue;
        final la = double.tryParse('${e['lat']}');
        final ln = double.tryParse('${e['lon']}');
        if (la == null || ln == null) continue;
        out.add(GeoResult('${e['display_name'] ?? q}', la, ln));
      }
      return out;
    } finally {
      client.close(force: true);
    }
  }
}
