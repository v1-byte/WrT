import 'dart:convert';

/// Profil identitas browser untuk WebView (setara Profile.kt asli).
class IdentityProfile {
  final String id;
  final String name;
  final String userAgent;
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
  final bool javaScriptEnabled;

  const IdentityProfile({
    required this.id,
    this.name = 'Default',
    this.userAgent = '',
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
    this.javaScriptEnabled = true,
  });

  IdentityProfile copyWith({
    String? id,
    String? name,
    String? userAgent,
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
    bool? javaScriptEnabled,
  }) {
    return IdentityProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      userAgent: userAgent ?? this.userAgent,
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
      javaScriptEnabled: javaScriptEnabled ?? this.javaScriptEnabled,
    );
  }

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
      platform: safePlatform,
      language: safeLang,
      timezone: safeTz,
      screenWidth: screenWidth.clamp(240, 8192),
      screenHeight: screenHeight.clamp(320, 16384),
      cores: cores.clamp(1, 64),
      memoryGb: memoryGb.clamp(1, 128),
      proxy: clean(proxy, 256),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'userAgent': userAgent,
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
        'javaScriptEnabled': javaScriptEnabled,
      };

  factory IdentityProfile.fromJson(Map<String, dynamic> j) => IdentityProfile(
        id: j['id'] as String? ?? 'default',
        name: j['name'] as String? ?? 'Default',
        userAgent: j['userAgent'] as String? ?? '',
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
