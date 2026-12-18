import 'dart:convert';

/// Profil identitas browser untuk WebView (setara Profile.kt asli).
class IdentityProfile {
  final String id;
  final String name;
  final String userAgent;

  /// Nama/model perangkat (mis. SM-S918B, Pixel 8). Dipakai menyusun User-Agent
  /// bila [userAgent] kosong.
  final String deviceModel;

  /// Versi Android untuk User-Agent yang disusun dari [deviceModel].
  final String androidVersion;
  final String platform;
  final String language;
  final String timezone;
  final int screenWidth;
  final int screenHeight;
  final int cores;
  final int memoryGb;
  final int canvasSeed;
  final bool blockWebRtc;
  final String proxy; // host:port, kosong = tanpa proxy

  /// Rujukan ke daftar proxy (Manajer Proxy). Kosong = pakai [proxy] lama.
  /// Bila diisi, proxy itu dicoba dulu, lalu cadangan bila failover aktif.
  final String proxyId;
  final bool javaScriptEnabled;

  const IdentityProfile({
    required this.id,
    this.name = 'Default',
    this.userAgent = '',
    this.deviceModel = '',
    this.androidVersion = '14',
    this.platform = 'Linux armv81',
    this.language = 'id-ID',
    this.timezone = 'Asia/Jakarta',
    this.screenWidth = 412,
    this.screenHeight = 915,
    this.cores = 8,
    this.memoryGb = 8,
    this.canvasSeed = 1,
    this.blockWebRtc = true,
    this.proxy = '',
    this.proxyId = '',
    this.javaScriptEnabled = true,
  });

  IdentityProfile copyWith({
    String? id,
    String? name,
    String? userAgent,
    String? deviceModel,
    String? androidVersion,
    String? platform,
    String? language,
    String? timezone,
    int? screenWidth,
    int? screenHeight,
    int? cores,
    int? memoryGb,
    int? canvasSeed,
    bool? blockWebRtc,
    String? proxy,
    String? proxyId,
    bool? javaScriptEnabled,
  }) {
    return IdentityProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      userAgent: userAgent ?? this.userAgent,
      deviceModel: deviceModel ?? this.deviceModel,
      androidVersion: androidVersion ?? this.androidVersion,
      platform: platform ?? this.platform,
      language: language ?? this.language,
      timezone: timezone ?? this.timezone,
      screenWidth: screenWidth ?? this.screenWidth,
      screenHeight: screenHeight ?? this.screenHeight,
      cores: cores ?? this.cores,
      memoryGb: memoryGb ?? this.memoryGb,
      canvasSeed: canvasSeed ?? this.canvasSeed,
      blockWebRtc: blockWebRtc ?? this.blockWebRtc,
      proxy: proxy ?? this.proxy,
      proxyId: proxyId ?? this.proxyId,
      javaScriptEnabled: javaScriptEnabled ?? this.javaScriptEnabled,
    );
  }

  /// Zona waktu IANA yang wajar (mis. `Asia/Jakarta`, `America/Argentina/Buenos_Aires`,
  /// `UTC`). Bukan daftar lengkap IANA, hanya cek bentuk supaya teks sembarang
  /// tidak masuk ke skrip penyamaran dan menimbulkan galat di WebView.
  static bool isValidTimezone(String v) => RegExp(
          r'^(?:UTC|GMT|[A-Za-z]+(?:_[A-Za-z]+)*(?:/[A-Za-z0-9]+(?:[_+\-][A-Za-z0-9]+)*){1,2})$')
      .hasMatch(v.trim());

  /// Kode bahasa BCP-47 sederhana (mis. `id-ID`, `en`, `zh-Hant-TW`).
  static bool isValidLanguage(String v) =>
      RegExp(r'^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8}){0,3}$').hasMatch(v.trim());

  /// Hanya huruf, angka, spasi, titik, garis bawah, plus, dan minus; panjang
  /// maks. 40. Karakter `;` `(` `)` dibuang agar tidak merusak bentuk UA.
  static String cleanDeviceModel(String v) {
    final t = v.replaceAll(RegExp(r'[^A-Za-z0-9 ._+\-]'), '').trim();
    return t.length <= 40 ? t : t.substring(0, 40).trim();
  }

  /// Hanya angka dan titik (mis. `14`, `13.1`); kosong kembali ke `14`.
  static String cleanAndroidVersion(String v) {
    final t = v.replaceAll(RegExp(r'[^0-9.]'), '');
    final s = t.length <= 8 ? t : t.substring(0, 8);
    return s.isEmpty ? '14' : s;
  }

  /// User-Agent yang benar-benar dipakai: UA manual bila diisi; bila kosong
  /// tetapi [deviceModel] ada, disusun dari model + versi Android; selain itu
  /// kosong (artinya pakai UA bawaan WebView).
  String get effectiveUserAgent {
    final manual = userAgent.trim();
    if (manual.isNotEmpty) return manual;
    final model = cleanDeviceModel(deviceModel);
    if (model.isEmpty) return '';
    final ver = cleanAndroidVersion(androidVersion);
    return 'Mozilla/5.0 (Linux; Android $ver; $model) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/121.0.0.0 Mobile Safari/537.36';
  }

  /// True bila profil ini diharapkan memakai proxy (string lama atau daftar).
  bool get hasProxy => proxy.trim().isNotEmpty || proxyId.trim().isNotEmpty;

  /// Clamp & bersihkan nilai sebelum dipakai di WebView.
  IdentityProfile sanitized() {
    String clean(String v, int max) {
      final t = v.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
      if (t.isEmpty) return '';
      return t.length <= max ? t : t.substring(0, max);
    }

    final tzClean = clean(timezone, 80);
    final safeTz = isValidTimezone(tzClean) ? tzClean : 'Asia/Jakarta';
    final langClean = clean(language, 40);
    final safeLang = isValidLanguage(langClean) ? langClean : 'id-ID';
    final safeName = clean(name, 40).isEmpty ? 'WRT Default' : clean(name, 40);
    final safePlatform = clean(platform, 64).isEmpty ? 'Android' : clean(platform, 64);

    return copyWith(
      name: safeName,
      userAgent: clean(userAgent, 512),
      deviceModel: cleanDeviceModel(deviceModel),
      androidVersion: cleanAndroidVersion(androidVersion),
      platform: safePlatform,
      language: safeLang,
      timezone: safeTz,
      screenWidth: screenWidth.clamp(240, 8192),
      screenHeight: screenHeight.clamp(320, 16384),
      cores: cores.clamp(1, 64),
      memoryGb: memoryGb.clamp(1, 128),
      canvasSeed: canvasSeed.clamp(0, 2147483647),
      proxy: clean(proxy, 256),
      proxyId: clean(proxyId, 64),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'userAgent': userAgent,
        'deviceModel': deviceModel,
        'androidVersion': androidVersion,
        'platform': platform,
        'language': language,
        'timezone': timezone,
        'screenWidth': screenWidth,
        'screenHeight': screenHeight,
        'cores': cores,
        'memoryGb': memoryGb,
        'canvasSeed': canvasSeed,
        'blockWebRtc': blockWebRtc,
        'proxy': proxy,
        'proxyId': proxyId,
        'javaScriptEnabled': javaScriptEnabled,
      };

  /// Pembacaan yang toleran: angka boleh berupa int, double (412.0), atau teks
  /// ("412"); tipe yang salah memakai nilai bawaan, tidak melempar galat. Data
  /// dari berkas impor atau penyimpanan lama tidak boleh merusak seluruh daftar.
  factory IdentityProfile.fromJson(Map<String, dynamic> j) {
    String str(String k, String d) {
      final v = j[k];
      return v is String ? v : d;
    }

    int num_(String k, int d) {
      final v = j[k];
      if (v is num) return v.isFinite ? v.toInt() : d;
      if (v is String) return int.tryParse(v.trim()) ?? d;
      return d;
    }

    bool bool_(String k, bool d) {
      final v = j[k];
      if (v is bool) return v;
      if (v is String) {
        final t = v.trim().toLowerCase();
        if (t == 'true') return true;
        if (t == 'false') return false;
      }
      return d;
    }

    return IdentityProfile(
      id: str('id', '').trim().isEmpty ? 'default' : str('id', '').trim(),
      name: str('name', 'Default'),
      userAgent: str('userAgent', ''),
      deviceModel: str('deviceModel', ''),
      androidVersion: str('androidVersion', '14'),
      platform: str('platform', 'Linux armv81'),
      language: str('language', 'id-ID'),
      timezone: str('timezone', 'Asia/Jakarta'),
      screenWidth: num_('screenWidth', 412),
      screenHeight: num_('screenHeight', 915),
      cores: num_('cores', 8),
      memoryGb: num_('memoryGb', 8),
      canvasSeed: num_('canvasSeed', 1),
      blockWebRtc: bool_('blockWebRtc', true),
      proxy: str('proxy', ''),
      proxyId: str('proxyId', ''),
      javaScriptEnabled: bool_('javaScriptEnabled', true),
    );
  }

  String toJsonString() => jsonEncode(toJson());

  factory IdentityProfile.fromJsonString(String s) =>
      IdentityProfile.fromJson(jsonDecode(s) as Map<String, dynamic>);

  static IdentityProfile defaultProfile() => const IdentityProfile(
        id: 'default',
        name: 'WRT Default',
        language: 'id-ID',
        timezone: 'Asia/Jakarta',
        blockWebRtc: true,
      );
}
