import 'dart:convert';

/// Lokasi custom yang disimpan pengguna (nama + koordinat).
class SavedLocation {
  final String id;
  final String name;
  final double lat;
  final double lng;
  final bool favorite;

  const SavedLocation({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    this.favorite = false,
  });

  SavedLocation copyWith({String? name, double? lat, double? lng, bool? favorite}) =>
      SavedLocation(
        id: id,
        name: name ?? this.name,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
        favorite: favorite ?? this.favorite,
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'lat': lat, 'lng': lng, 'favorite': favorite};

  factory SavedLocation.fromJson(Map<String, dynamic> j) => SavedLocation(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? 'Lokasi',
        lat: (j['lat'] as num?)?.toDouble() ?? 0,
        lng: (j['lng'] as num?)?.toDouble() ?? 0,
        favorite: j['favorite'] as bool? ?? false,
      );

  String toJsonString() => jsonEncode(toJson());

  factory SavedLocation.fromJsonString(String s) =>
      SavedLocation.fromJson(jsonDecode(s) as Map<String, dynamic>);

  String get coordLabel => '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
}

/// Favorit di atas, urutan simpan tetap di dalam masing-masing kelompok.
List<SavedLocation> sortSavedLocations(List<SavedLocation> l) {
  final fav = [for (final s in l) if (s.favorite) s];
  final rest = [for (final s in l) if (!s.favorite) s];
  return [...fav, ...rest];
}

/// Lokasi yang sedang dipakai sebagai "lokasi berada" (mock GPS + WebView).
class ActiveLocation {
  final String name;
  final double lat;
  final double lng;
  final double accuracy; // meter

  const ActiveLocation({
    required this.name,
    required this.lat,
    required this.lng,
    this.accuracy = 10,
  });

  Map<String, dynamic> toJson() =>
      {'name': name, 'lat': lat, 'lng': lng, 'accuracy': accuracy};

  factory ActiveLocation.fromJson(Map<String, dynamic> j) => ActiveLocation(
        name: j['name'] as String? ?? 'Lokasi custom',
        lat: (j['lat'] as num?)?.toDouble() ?? 0,
        lng: (j['lng'] as num?)?.toDouble() ?? 0,
        accuracy: (j['accuracy'] as num?)?.toDouble() ?? 10,
      );
}
