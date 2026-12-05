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

    final safeTz = clean(timezone, 80).isEmpty ? 'Asia/Jakarta' : clean(timezone, 80);
    final safeLang = clean(language, 40).isEmpty ? 'id-ID' : clean(language, 40);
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

  factory IdentityProfile.fromJson(Map<String, dynamic> j) => IdentityProfile(
        id: j['id'] as String? ?? 'default',
        name: j['name'] as String? ?? 'Default',
        userAgent: j['userAgent'] as String? ?? '',
        deviceModel: j['deviceModel'] as String? ?? '',
        androidVersion: j['androidVersion'] as String? ?? '14',
        platform: j['platform'] as String? ?? 'Linux armv81',
        language: j['language'] as String? ?? 'id-ID',
        timezone: j['timezone'] as String? ?? 'Asia/Jakarta',
        screenWidth: j['screenWidth'] as int? ?? 412,
        screenHeight: j['screenHeight'] as int? ?? 915,
        cores: j['cores'] as int? ?? 8,
        memoryGb: j['memoryGb'] as int? ?? 8,
        canvasSeed: j['canvasSeed'] as int? ?? 1,
        blockWebRtc: j['blockWebRtc'] as bool? ?? true,
        proxy: j['proxy'] as String? ?? '',
        proxyId: j['proxyId'] as String? ?? '',
        javaScriptEnabled: j['javaScriptEnabled'] as bool? ?? true,
      );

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
