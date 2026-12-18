import 'package:shared_preferences/shared_preferences.dart';
import '../models/device_profile.dart';
import 'location_service.dart';
import 'net_route.dart' show TextFetcher;
import 'prefs_keys.dart';

/// Simpan/baca profil perangkat (Setting profil) di SharedPreferences.
class DeviceProfileService {
  Future<DeviceProfile> load() async {
    final prefs = await SharedPreferences.getInstance();
    return DeviceProfile.fromJsonString(prefs.getString(PrefsKeys.deviceProfile));
  }

  Future<void> save(DeviceProfile p) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefsKeys.deviceProfile, p.trimmed().toJsonString());
  }

  /// Teks lokasi -> koordinat. Mengerti "lat, lng" / tautan Maps; selain itu
  /// dicari lewat OpenStreetMap (butuh internet). Gagal -> null.
  static Future<(double, double)?> resolveLocation(String text, {TextFetcher? fetcher}) async {
    final t = text.trim();
    final c = LocationService.parseCoordinates(t);
    if (c != null) return c;
    try {
      final r = await LocationService(fetcher: fetcher).search(t);
      if (r.isNotEmpty) return (r.first.lat, r.first.lng);
    } catch (_) {}
    return null;
  }
}
