import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/saved_location.dart';
import 'net_route.dart' show TextFetcher;

class GeoResult {
  final String name;
  final double lat;
  final double lng;
  const GeoResult(this.name, this.lat, this.lng);
}

/// Hasil geokode balik: nama singkat + wilayah untuk sebuah koordinat.
class PlaceInfo {
  final String shortName; // mis. "Gambir, Jakarta Pusat"
  final String region; // mis. "DKI Jakarta, Indonesia"
  final String fullName;
  final String countryCode; // huruf kecil, mis. "id"
  const PlaceInfo({
    required this.shortName,
    required this.region,
    required this.fullName,
    required this.countryCode,
  });
  bool get isIndonesia => countryCode == 'id';
}

/// Penyimpanan lokasi custom, lokasi aktif, parser koordinat, dan pencarian tempat.
class LocationService {
  /// Pengambil teks yang mengikuti rute proxy. null = koneksi langsung (lama).
  final TextFetcher? fetcher;

  LocationService({this.fetcher});

  Future<String> _get(Uri uri, String userAgent, Duration timeout) async {
    // Gagal tertutup: tanpa fetcher (rute proxy profil) permintaan TIDAK
    // dikirim lewat koneksi langsung. Semua pemanggil di app memberi
    // app.routedFetcher; jalur langsung sengaja dihapus agar tidak bocor
    // diam-diam di kode baru.
    final f = fetcher;
    if (f == null) {
      throw StateError('Pencarian lokasi butuh rute proxy (fetcher).');
    }
    return f(uri, headers: {'User-Agent': userAgent}, timeout: timeout);
  }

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

  Future<void> setFavorite(String id, bool v) async {
    final all = await loadSaved();
    final i = all.indexWhere((e) => e.id == id);
    if (i < 0) return;
    all[i] = all[i].copyWith(favorite: v);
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

  // ---------- Batas Indonesia (untuk tampilan awal peta) ----------
  static const double idSouth = -11.2;
  static const double idNorth = 6.2;
  static const double idWest = 94.9;
  static const double idEast = 141.1;

  /// Kotak kasar yang memuat seluruh kepulauan Indonesia (bukan batas negara).
  static bool inIndonesiaBox(double lat, double lng) =>
      lat >= idSouth && lat <= idNorth && lng >= idWest && lng <= idEast;

  /// Ringkas alamat Nominatim (`address`) menjadi nama singkat + wilayah.
  static PlaceInfo placeFromAddress(Map<String, dynamic> j) {
    final a = (j['address'] is Map)
        ? Map<String, dynamic>.from(j['address'] as Map)
        : <String, dynamic>{};
    String? pick(List<String> keys) {
      for (final k in keys) {
        final v = a[k];
        if (v is String && v.trim().isNotEmpty) return v.trim();
      }
      return null;
    }

    final local = pick(['road', 'neighbourhood', 'suburb', 'village', 'hamlet']);
    final district = pick(['city_district', 'suburb', 'municipality', 'county']);
    final city = pick(['city', 'town', 'regency', 'county', 'state_district']);
    final state = pick(['state', 'province', 'region']);
    final country = pick(['country']) ?? '';
    final code = ((a['country_code'] as String?) ?? '').toLowerCase();

    final shortParts = <String>[];
    for (final p in [local, district ?? city]) {
      if (p != null && !shortParts.contains(p)) shortParts.add(p);
    }
    final full = '${j['display_name'] ?? ''}';
    final shortName = shortParts.isNotEmpty
        ? shortParts.take(2).join(', ')
        : (full.isNotEmpty ? full.split(',').take(2).join(',').trim() : '');
    final regionParts = <String>[
      if (state != null) state,
      if (country.isNotEmpty) country,
    ];
    return PlaceInfo(
      shortName: shortName,
      region: regionParts.join(', '),
      fullName: full,
      countryCode: code,
    );
  }

  // ---------- Geokode balik (koordinat → nama tempat) ----------
  Future<PlaceInfo?> reverse(double lat, double lng) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'lat': lat.toStringAsFixed(6),
        'lon': lng.toStringAsFixed(6),
        'format': 'jsonv2',
        'zoom': '16',
        'addressdetails': '1',
        'accept-language': 'id',
      });
      final body = await _get(uri, 'WRT/1.15 (location reverse)', const Duration(seconds: 10));
      final j = jsonDecode(body);
      if (j is! Map || j['error'] != null) return null;
      return placeFromAddress(Map<String, dynamic>.from(j));
    } catch (_) {
      return null;
    }
  }

  // ---------- Cari tempat (OpenStreetMap Nominatim) ----------
  Future<List<GeoResult>> search(String query, {bool indonesiaOnly = false}) async {
    final q = query.trim();
    if (q.length < 3) return [];
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': q,
      'format': 'jsonv2',
      'limit': '6',
      'accept-language': 'id',
      if (indonesiaOnly) 'countrycodes': 'id',
    });
    final body = await _get(uri, 'WRT/1.15 (location search)', const Duration(seconds: 12));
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
  }
}
