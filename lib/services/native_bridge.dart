import 'package:flutter/services.dart';

class NativeBridge {
  static const _ch = MethodChannel('com.frostbyte.wrt/native');

  static Future<String?> apkPath(String packageName) =>
      _ch.invokeMethod<String>('apkPath', {'package': packageName});

  /// base.apk lalu split APK (config dan fitur). null bila paket tidak ditemukan.
  static Future<List<String>?> apkPaths(String packageName) async {
    final r = await _ch.invokeListMethod<String>('apkPaths', {'package': packageName});
    return r;
  }

  static Future<bool> startMockLocation(
    double lat,
    double lng, {
    double accuracy = 10,
  }) async {
    final r = await _ch.invokeMethod<bool>('startMockLocation', {
      'lat': lat,
      'lng': lng,
      'accuracy': accuracy,
    });
    return r ?? false;
  }

  static Future<void> stopMockLocation() async {
    await _ch.invokeMethod('stopMockLocation');
  }

  static Future<Map<String, dynamic>> mockLocationStatus() async {
    final r = await _ch.invokeMethod<Map>('mockLocationStatus');
    return Map<String, dynamic>.from(r ?? {});
  }

  static Future<bool> canDrawOverlays() async {
    return await _ch.invokeMethod<bool>('canDrawOverlays') ?? false;
  }

  static Future<void> requestOverlayPermission() async {
    await _ch.invokeMethod('requestOverlayPermission');
  }

  static Future<void> openAppDetails() async {
    await _ch.invokeMethod('openAppDetails');
  }

  /// [lines] = status lines shown in floating panel (e.g. "✓ Fingerprint").
  static Future<bool> startOverlay({String lines = ''}) async {
    return await _ch.invokeMethod<bool>('startOverlay', {'lines': lines}) ?? false;
  }

  static Future<void> updateOverlay({String lines = ''}) async {
    await _ch.invokeMethod('updateOverlay', {'lines': lines});
  }

  /// Nama perangkat kustom (Setting profil) untuk badge W Engine. Kosong = pakai
  /// nama model ponsel.
  static Future<void> setOverlayDevice(String name) async {
    try {
      await _ch.invokeMethod('setOverlayDevice', {'name': name});
    } catch (_) {}
  }

  static Future<void> stopOverlay() async {
    await _ch.invokeMethod('stopOverlay');
  }

  static Future<bool> overlayActive() async {
    final r = await _ch.invokeMethod<Map>('overlayStatus');
    return (r?['active'] as bool?) ?? false;
  }

  static Future<Map<String, int>> trafficCounters() async {
    try {
      final r = await _ch.invokeMethod<Map>('trafficCounters');
      return Map<String, int>.from(r ?? {});
    } catch (_) {
      return {'rx': 0, 'tx': 0};
    }
  }

  static Future<Map<String, dynamic>> networkStatus() async {
    try {
      final r = await _ch.invokeMethod<Map>('networkStatus');
      return Map<String, dynamic>.from(r ?? {});
    } catch (_) {
      return {'online': false, 'type': 'unknown', 'label': '—'};
    }
  }

  /// Terapkan proxy (host:port) ke semua WebView app. false = tidak didukung/gagal.
  static Future<bool> setWebProxy(String proxy) async {
    try {
      return await _ch.invokeMethod<bool>('setWebProxy', {'proxy': proxy}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> clearWebProxy() async {
    try {
      await _ch.invokeMethod('clearWebProxy');
    } catch (_) {}
  }

  // ---- URL dari Share / tautan yang dibuka dengan WRT ----
  static void Function(String url)? onSharedUrl;
  static bool _handlerSet = false;

  /// Aksi dari tombol melayang (mis. "copilot"), dikirim native ke Flutter.
  static void Function(String action)? onFloatAction;

  /// Saklar AI diubah dari tombol melayang (di luar app). true = AI aktif.
  static void Function(bool enabled)? onAiToggled;

  /// Pasang pendengar panggilan native -> Flutter (aman dipanggil berulang).
  static void listen() => _ensureHandler();

  static void _ensureHandler() {
    if (_handlerSet) return;
    _handlerSet = true;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'onSharedUrl' && call.arguments is String) {
        onSharedUrl?.call(call.arguments as String);
      }
      if (call.method == 'onFloatAction' && call.arguments is String) {
        onFloatAction?.call(call.arguments as String);
      }
      if (call.method == 'onAiToggled' && call.arguments is bool) {
        onAiToggled?.call(call.arguments as bool);
      }
      return null;
    });
  }

  // ---- AI melayang: konfigurasi, on/off, izin baca layar ----

  /// Kirim pengaturan AI ke panel melayang (native membaca dari sini).
  static Future<void> setAiConfig({
    required bool enabled,
    required bool readScreen,
    required String key,
    required String model,
    required String provider,
    required String workerEndpoint,
    String fallbackProvider = '',
    String fallbackKey = '',
    String fallbackModel = '',
  }) async {
    try {
      await _ch.invokeMethod('setAiConfig', {
        'fallbackProvider': fallbackProvider,
        'fallbackKey': fallbackKey,
        'fallbackModel': fallbackModel,
        'enabled': enabled,
        'readScreen': readScreen,
        'key': key,
        'model': model,
        'provider': provider,
        'workerEndpoint': workerEndpoint,
      });
    } catch (_) {}
  }

  // ---- Router (Kecepatan WiFi di kolom W Engine) ----

  /// Alamat router yang diizinkan (harus sama dengan RouterHost.ALLOWED di Kotlin).
  static const routerHosts = [
    '192.168.8.1',
    '192.168.3.1',
    '192.168.1.1',
    '192.168.0.1',
    '192.168.100.1',
  ];

  /// Simpan alamat, nama pengguna, dan (bila diisi) kata sandi router untuk kolom W Engine.
  /// [password] null = biarkan yang tersimpan; string kosong = hapus.
  static Future<bool> setRouterConfig({
    required String host,
    required String user,
    String? password,
  }) async {
    try {
      final ok = await _ch.invokeMethod('setRouterConfig', {
        'host': host,
        'user': user,
        if (password != null) 'password': password,
      });
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// {host, user, hasPassword}; kosong bila native tidak menjawab.
  static Future<Map<String, dynamic>> routerConfig() async {
    try {
      final r = await _ch.invokeMethod('routerConfig');
      if (r is Map) return Map<String, dynamic>.from(r);
    } catch (_) {}
    return {};
  }

  /// Mode Agen: izin AI mengetuk/mengetik di aplikasi lain, dan mode otomatis.
  static Future<void> setAiAgent({
    required bool agent,
    required bool auto,
    bool settings = false,
  }) async {
    try {
      await _ch.invokeMethod('setAiAgent', {'agent': agent, 'auto': auto, 'settings': settings});
    } catch (_) {}
  }

  static Future<void> setAiEnabled(bool v) async {
    try {
      await _ch.invokeMethod('setAiEnabled', {'enabled': v});
    } catch (_) {}
  }

  /// Saklar AICC. Nilainya sama dengan yang dibaca panel overlay (AiPrefs.aicc).
  static Future<void> setAicc(bool on) async {
    try {
      await _ch.invokeMethod('setAicc', {'on': on});
    } catch (_) {}
  }

  /// Buka profil AICC (panel kendali agen, dikunci PIN) di overlay native.
  /// False bila tombol AI melayang belum hidup.
  static Future<bool> openAicc() async {
    try {
      return await _ch.invokeMethod<bool>('openAicc') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Tema W-Enggine di luar WRT: wrt (ikut tema WRT), system, dark, light. Nilai tak dikenal dibaca wrt.
  static Future<String> overlayTheme() async {
    try {
      return normalizeOverlayTheme(await _ch.invokeMethod<String>('overlayTheme'));
    } catch (_) {
      return 'wrt';
    }
  }

  static Future<String> setOverlayTheme(String mode) async {
    try {
      return normalizeOverlayTheme(
          await _ch.invokeMethod<String>('setOverlayTheme', {'mode': normalizeOverlayTheme(mode)}));
    } catch (_) {
      return normalizeOverlayTheme(mode);
    }
  }

  /// Efek partikel di kolom W-Enggine: off, saver, full (bawaan).
  static Future<String> particleMode() async {
    try {
      return normalizeParticleMode(await _ch.invokeMethod<String>('particleMode'));
    } catch (_) {
      return 'full';
    }
  }

  static Future<String> setParticleMode(String mode) async {
    try {
      return normalizeParticleMode(
          await _ch.invokeMethod<String>('setParticleMode', {'mode': normalizeParticleMode(mode)}));
    } catch (_) {
      return normalizeParticleMode(mode);
    }
  }

  /// Sama dengan ParticleMode.normalize di Kotlin.
  static String normalizeParticleMode(String? raw) =>
      const ['off', 'saver', 'full'].contains(raw) ? raw! : 'full';

  /// Sama dengan OverlayTheme.normalize di Kotlin.
  static String normalizeOverlayTheme(String? raw) =>
      const ['wrt', 'system', 'dark', 'light'].contains(raw) ? raw! : 'wrt';

  static Future<void> setAiReadScreen(bool v) async {
    try {
      await _ch.invokeMethod('setAiReadScreen', {'on': v});
    } catch (_) {}
  }

  /// enabled, readScreen, aicc, agent, agentSettings, agentAuto, pro, accessibility (izin baca layar
  /// sudah menyala), overlay. Izin agen di native adalah sumber kebenaran (lihat AppState._adoptNativeAgentState).
  static Future<Map<String, dynamic>> aiState() async {
    try {
      final r = await _ch.invokeMethod<Map>('aiState');
      return Map<String, dynamic>.from(r ?? {});
    } catch (_) {
      return {};
    }
  }

  /// Kapsul "WRT" di tepi layar = pintasan tombol Aksesibilitas bawaan Android (bukan overlay WRT).
  /// Mencoba membuangnya; hasil: {present: ada atau tidak, removed: berhasil dibuang}.
  static Future<Map<String, dynamic>> a11yShortcut() async {
    try {
      final r = await _ch.invokeMethod<Map>('a11yShortcut');
      return r == null ? const {} : Map<String, dynamic>.from(r);
    } catch (_) {
      return const {};
    }
  }

  static Future<void> openAccessibilitySettings() async {
    try {
      await _ch.invokeMethod('openAccessibilitySettings');
    } catch (_) {}
  }

  static Future<String?> getInitialFloatAction() async {
    _ensureHandler();
    try {
      return await _ch.invokeMethod<String>('getInitialFloatAction');
    } catch (_) {
      return null;
    }
  }

  static Future<String?> getInitialSharedUrl() async {
    _ensureHandler();
    try {
      return await _ch.invokeMethod<String>('getInitialSharedUrl');
    } catch (_) {
      return null;
    }
  }

  static Future<void> openDeveloperSettings() async {
    await _ch.invokeMethod('openDeveloperSettings');
  }

  static Future<void> openAppSettings() async {
    await _ch.invokeMethod('openAppSettings');
  }

  /// Pengaturan jaringan & internet Android (Wi‑Fi, seluler, Private DNS).
  static Future<void> openNetworkSettings() async {
    await _ch.invokeMethod('openNetworkSettings');
  }

  /// Paket/versi Android System WebView dan dukungan override proxy.
  /// Kosong jika native tidak menjawab.
  static Future<Map<String, dynamic>> webViewInfo() async {
    try {
      final r = await _ch.invokeMethod<Map>('webViewInfo');
      return Map<String, dynamic>.from(r ?? {});
    } catch (_) {
      return {};
    }
  }

  // ---- Kesiapan, kontrol cepat, kunci ----

  /// devOptions, appSelected, notifications, batteryExempt, overlay,
  /// proxySupported, sdk. Kosong bila native tidak menjawab.
  static Future<Map<String, dynamic>> readinessStatus() async {
    try {
      final r = await _ch.invokeMethod<Map>('readinessStatus');
      return Map<String, dynamic>.from(r ?? {});
    } catch (_) {
      return {};
    }
  }

  static Future<void> openNotificationSettings() async {
    try {
      await _ch.invokeMethod('openNotificationSettings');
    } catch (_) {}
  }

  /// Dialog sistem "abaikan optimasi baterai" (cadangan: layar pengaturannya).
  static Future<void> requestIgnoreBattery() async {
    try {
      await _ch.invokeMethod('requestIgnoreBattery');
    } catch (_) {}
  }

  /// Server DNS jaringan aktif, status Private DNS, dan zona waktu asli perangkat.
  static Future<Map<String, dynamic>> dnsInfo() async {
    try {
      final r = await _ch.invokeMethod<Map>('dnsInfo');
      return Map<String, dynamic>.from(r ?? {});
    } catch (_) {
      return {};
    }
  }

  /// FLAG_SECURE: sembunyikan isi di aplikasi terbaru dan blokir tangkapan layar.
  static Future<void> setSecureScreen(bool on) async {
    try {
      await _ch.invokeMethod('setSecureScreen', {'on': on});
    } catch (_) {}
  }

  /// Android 13+: minta sistem menambahkan Quick Settings Tile. false = tidak
  /// didukung / ditolak (tambahkan manual lewat panel Pengaturan cepat).
  static Future<bool> requestAddTile() async {
    try {
      return await _ch.invokeMethod<bool>('requestAddTile') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Status izin lokasi untuk pengukuran nyata di EME, tanpa menampilkan dialog.
  /// Kunci: `state` (granted | approximate | denied), `fine`, `coarse`.
  /// `blocked` hanya muncul dari [requestLocationPermission], karena Android tidak
  /// membedakan "belum pernah ditanya" dan "diblokir" sebelum dialog dicoba.
  static Future<Map<String, dynamic>> locationPermissionStatus() async {
    try {
      final r = await _ch.invokeMethod<Map>('locationPermissionStatus');
      return Map<String, dynamic>.from(r ?? {});
    } catch (_) {
      return {'state': 'denied', 'fine': false, 'coarse': false};
    }
  }

  /// Tampilkan dialog izin lokasi (presisi + perkiraan). Hasil sama bentuknya dengan
  /// [locationPermissionStatus]; `state` bisa `blocked` bila pengguna menolak dan
  /// sistem tidak akan bertanya lagi (arahkan ke [openAppSettings]).
  static Future<Map<String, dynamic>> requestLocationPermission() async {
    try {
      final r = await _ch.invokeMethod<Map>('requestLocationPermission');
      return Map<String, dynamic>.from(r ?? {});
    } catch (_) {
      return {'state': 'denied', 'fine': false, 'coarse': false};
    }
  }

  /// Minta izin legacy pada Android 9 dan lebih lama; Android 10+ memakai
  /// penyimpanan terlingkup dan tidak memerlukan izin ini.
  static Future<bool> requestDownloadPermission() async {
    try {
      return await _ch.invokeMethod<bool>('requestDownloadPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<int?> enqueueMediaDownload({
    required String url,
    required String filename,
    required String mimeType,
    required String userAgent,
    required String referer,
    required String cookie,
  }) async {
    return _ch.invokeMethod<int>('enqueueMediaDownload', {
      'url': url,
      'filename': filename,
      'mimeType': mimeType,
      'userAgent': userAgent,
      'referer': referer,
      'cookie': cookie,
    });
  }

  // ---- Pembaruan APK (sideload) ----
  static Future<bool> canInstallApks() async {
    try {
      return await _ch.invokeMethod<bool>('canInstallApks') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openInstallSettings() async {
    try {
      await _ch.invokeMethod('openInstallSettings');
    } catch (_) {}
  }

  /// Membuka pemasang sistem untuk APK di cache aplikasi.
  static Future<void> installApk(String path) =>
      _ch.invokeMethod('installApk', {'path': path});

  // ---- VPN lokal (DNS-only atau tun2socks full tunnel) ----

  /// Dialog izin VPN sistem. true = diizinkan.
  static Future<bool> vpnPrepare() async {
    try {
      return await _ch.invokeMethod<bool>('vpnPrepare') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Menyalakan VPN lokal. Full tunnel saat SOCKS5 dipilih; kredensial hanya
  /// diteruskan sementara ke Android dan tidak disimpan oleh bridge.
  static Future<bool> vpnStart({
    required List<String> dns,
    String proxyHost = '',
    int proxyPort = 0,
    bool fullTunnel = false,
    String proxyUsername = '',
    String proxyPassword = '',
  }) async {
    final r = await _ch.invokeMethod<bool>('vpnStart', {
      'dns': dns,
      'proxyHost': proxyHost,
      'proxyPort': proxyPort,
      'fullTunnel': fullTunnel,
      'proxyUsername': proxyUsername,
      'proxyPassword': proxyPassword,
    });
    return r ?? false;
  }

  static Future<void> vpnStop() async {
    try {
      await _ch.invokeMethod('vpnStop');
    } catch (_) {}
  }

  /// running, dns, proxy, fullTunnel, engineRunning, error, queries, failures.
  static Future<Map<String, dynamic>> vpnStatus() async {
    try {
      final r = await _ch.invokeMethod<Map>('vpnStatus');
      return Map<String, dynamic>.from(r ?? {});
    } catch (_) {
      return {};
    }
  }
}
