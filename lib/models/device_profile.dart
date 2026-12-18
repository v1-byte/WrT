import 'dart:convert';
import 'dart:io' show InternetAddress;
import 'device_catalog.dart';
import 'identity_profile.dart';
import 'saved_location.dart';

/// Profil perangkat sederhana (Setting profil): nama, IP, lokasi, dan email
/// perangkat yang dipakai login di Chrome. Semua kolom wajib diisi.
///
/// Bila lengkap, WRT Web memakainya otomatis di setiap situs:
/// - nama perangkat -> model di User-Agent (dan navigator.userAgent)
/// - lokasi -> posisi geolocation (butuh [lat]/[lng], dicari saat disimpan)
/// IP dan email hanya catatan profil: situs tidak bisa membacanya dari app.
class DeviceProfile {
  final String name;
  final String ip;
  final String location;
  final String email;

  /// Koordinat hasil pencarian [location]; null bila belum/tidak ditemukan.
  final double? lat;
  final double? lng;

  const DeviceProfile({
    this.name = '',
    this.ip = '',
    this.location = '',
    this.email = '',
    this.lat,
    this.lng,
  });

  static const empty = DeviceProfile();

  /// Pesan galat per kolom; null = valid.
  static String? nameError(String v) {
    if (v.trim().isEmpty) return 'Nama perangkat wajib diisi';
    // Nama dipakai di User-Agent: hanya karakter yang aman yang lolos.
    return IdentityProfile.cleanDeviceModel(v).isEmpty
        ? 'Pakai huruf, angka, spasi, titik, _ + atau -'
        : null;
  }

  static String? ipError(String v) {
    final t = v.trim();
    if (t.isEmpty) return 'IP perangkat wajib diisi';
    return InternetAddress.tryParse(t) == null
        ? 'Format IP tidak valid (contoh: 192.168.1.10)'
        : null;
  }

  static String? locationError(String v) =>
      v.trim().isEmpty ? 'Lokasi perangkat wajib diisi' : null;

  static String? emailError(String v) {
    final t = v.trim();
    if (t.isEmpty) return 'Email wajib diisi';
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(t)
        ? null
        : 'Format email tidak valid';
  }

  /// True bila keempat kolom terisi dan valid.
  bool get isComplete =>
      nameError(name) == null &&
      ipError(ip) == null &&
      locationError(location) == null &&
      emailError(email) == null;

  bool get hasCoords => lat != null && lng != null;

  /// Salinan dengan spasi di tepi dibuang.
  DeviceProfile trimmed() => DeviceProfile(
        name: name.trim(),
        ip: ip.trim(),
        location: location.trim(),
        email: email.trim(),
        lat: lat,
        lng: lng,
      );

  DeviceProfile withCoords(double? la, double? ln) => DeviceProfile(
        name: name,
        ip: ip,
        location: location,
        email: email,
        lat: la,
        lng: ln,
      );

  /// Perangkat katalog yang cocok dengan [name]; null bila nama tidak dikenal.
  DeviceSpec? get spec => findDeviceSpec(name);

  /// Profil identitas untuk WebView: bila profil perangkat lengkap, namanya
  /// menjadi model perangkat di User-Agent. UA manual dikosongkan agar nama
  /// ini yang terbaca situs.
  ///
  /// Nama yang ada di katalog ([findDeviceSpec]) membawa spesifikasi yang
  /// cocok: kode model di UA, versi Android, ukuran layar, core, dan RAM,
  /// supaya UA dan `navigator`/`screen` saling cocok. Nama yang tidak dikenal
  /// hanya mengganti model; spesifikasi tetap dari [base].
  /// Belum lengkap -> [base] apa adanya.
  IdentityProfile applyTo(IdentityProfile base) {
    if (!isComplete) return base;
    final s = spec;
    if (s == null) return base.copyWith(deviceModel: name.trim(), userAgent: '');
    return base.copyWith(
      deviceModel: s.uaModel,
      userAgent: '',
      androidVersion: s.androidVersion,
      screenWidth: s.screenWidth,
      screenHeight: s.screenHeight,
      cores: s.cores,
      memoryGb: s.memoryGb,
    );
  }

  /// Lokasi untuk geolocation WebView; null bila belum lengkap atau koordinat
  /// belum ditemukan.
  ActiveLocation? get webLocation {
    if (!isComplete || !hasCoords) return null;
    return ActiveLocation(name: location.trim(), lat: lat!, lng: lng!);
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'ip': ip,
        'location': location,
        'email': email,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
      };

  /// Pembacaan toleran: satu kolom bertipe salah tidak boleh membuat seluruh
  /// profil terbuang. Koordinat di luar jangkauan (atau hanya salah satunya)
  /// dianggap belum ditemukan, supaya lokasi tiruan tidak memakai titik palsu.
  factory DeviceProfile.fromJson(Map<String, dynamic> j) {
    String str(String k) {
      final v = j[k];
      return v is String ? v : '';
    }

    double? coord(String k) {
      final v = j[k];
      if (v is num && v.isFinite) return v.toDouble();
      if (v is String) {
        final d = double.tryParse(v.trim());
        if (d != null && d.isFinite) return d;
      }
      return null;
    }

    var la = coord('lat');
    var ln = coord('lng');
    if (la == null || ln == null || la.abs() > 90 || ln.abs() > 180) {
      la = null;
      ln = null;
    }
    return DeviceProfile(
      name: str('name'),
      ip: str('ip'),
      location: str('location'),
      email: str('email'),
      lat: la,
      lng: ln,
    );
  }

  String toJsonString() => jsonEncode(toJson());

  /// Kembali ke [empty] bila teks null, kosong, atau rusak.
  factory DeviceProfile.fromJsonString(String? s) {
    if (s == null || s.isEmpty) return empty;
    try {
      final d = jsonDecode(s);
      return d is Map<String, dynamic> ? DeviceProfile.fromJson(d) : empty;
    } catch (_) {
      return empty;
    }
  }
}
