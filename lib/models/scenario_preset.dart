import 'dart:convert';
import '../services/locale_map.dart';
import 'saved_location.dart';

/// Satu ketukan = lokasi + zona waktu + bahasa + proxy + akurasi.
/// Bahasa diturunkan dari zona waktu (lihat [localeForTimezone]); bila zona
/// tidak dikenal dipakai [languageFallback].
class ScenarioPreset {
  final String id;
  final String name;
  final String emoji;
  final String locationName;
  final double lat;
  final double lng;
  final double accuracy;
  final String timezone;

  /// Id entri di daftar proxy; kosong = tanpa proxy.
  final String proxyId;
  final String languageFallback;

  const ScenarioPreset({
    required this.id,
    required this.name,
    this.emoji = '📍',
    required this.locationName,
    required this.lat,
    required this.lng,
    this.accuracy = 15,
    required this.timezone,
    this.proxyId = '',
    this.languageFallback = 'en-US',
  });

  String get language => localeForTimezone(timezone) ?? languageFallback;

  ActiveLocation get location => ActiveLocation(
        name: locationName,
        lat: lat,
        lng: lng,
        accuracy: accuracy,
      );

  ScenarioPreset copyWith({
    String? name,
    String? emoji,
    String? locationName,
    double? lat,
    double? lng,
    double? accuracy,
    String? timezone,
    String? proxyId,
  }) =>
      ScenarioPreset(
        id: id,
        name: name ?? this.name,
        emoji: emoji ?? this.emoji,
        locationName: locationName ?? this.locationName,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
        accuracy: accuracy ?? this.accuracy,
        timezone: timezone ?? this.timezone,
        proxyId: proxyId ?? this.proxyId,
        languageFallback: languageFallback,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'emoji': emoji,
        'locationName': locationName,
        'lat': lat,
        'lng': lng,
        'accuracy': accuracy,
        'timezone': timezone,
        'proxyId': proxyId,
        'languageFallback': languageFallback,
      };

  factory ScenarioPreset.fromJson(Map<String, dynamic> j) => ScenarioPreset(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? 'Skenario',
        emoji: j['emoji'] as String? ?? '📍',
        locationName: j['locationName'] as String? ?? '',
        lat: (j['lat'] as num?)?.toDouble() ?? 0,
        lng: (j['lng'] as num?)?.toDouble() ?? 0,
        accuracy: (j['accuracy'] as num?)?.toDouble() ?? 15,
        timezone: j['timezone'] as String? ?? 'UTC',
        proxyId: j['proxyId'] as String? ?? '',
        languageFallback: j['languageFallback'] as String? ?? 'en-US',
      );

  static String encodeList(List<ScenarioPreset> l) =>
      jsonEncode(l.map((e) => e.toJson()).toList());

  static List<ScenarioPreset> decodeList(String? s) {
    if (s == null || s.isEmpty) return [];
    try {
      final d = jsonDecode(s);
      if (d is! List) return [];
      return d
          .whereType<Map>()
          .map((m) => ScenarioPreset.fromJson(Map<String, dynamic>.from(m)))
          .where((e) => e.id.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Contoh awal; pengguna mengikat proxy sendiri lewat layar Skenario.
  static List<ScenarioPreset> defaults() => const [
        ScenarioPreset(
          id: 'sg', name: 'Singapura', emoji: '🇸🇬',
          locationName: 'Singapura', lat: 1.3521, lng: 103.8198,
          timezone: 'Asia/Singapore',
        ),
        ScenarioPreset(
          id: 'id', name: 'Jakarta', emoji: '🇮🇩',
          locationName: 'Jakarta', lat: -6.2088, lng: 106.8456,
          timezone: 'Asia/Jakarta', languageFallback: 'id-ID',
        ),
        ScenarioPreset(
          id: 'jp', name: 'Tokyo', emoji: '🇯🇵',
          locationName: 'Tokyo', lat: 35.6762, lng: 139.6503,
          timezone: 'Asia/Tokyo',
        ),
        ScenarioPreset(
          id: 'gb', name: 'London', emoji: '🇬🇧',
          locationName: 'London', lat: 51.5074, lng: -0.1278,
          timezone: 'Europe/London',
        ),
        ScenarioPreset(
          id: 'us', name: 'New York', emoji: '🇺🇸',
          locationName: 'New York', lat: 40.7128, lng: -74.0060,
          timezone: 'America/New_York',
        ),
      ];
}
