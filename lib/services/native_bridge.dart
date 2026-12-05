import 'package:flutter/services.dart';

class NativeBridge {
  static const _ch = MethodChannel('com.frostbyte.wrt/native');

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

  /// [lines] = status lines shown in floating panel (e.g. "✓ Fingerprint").
  static Future<bool> startOverlay({String lines = ''}) async {
    return await _ch.invokeMethod<bool>('startOverlay', {'lines': lines}) ?? false;
  }

  static Future<void> updateOverlay({String lines = ''}) async {
    await _ch.invokeMethod('updateOverlay', {'lines': lines});
  }

  static Future<void> stopOverlay() async {
    await _ch.invokeMethod('stopOverlay');
  }

  static Future<bool> overlayActive() async {
    final r = await _ch.invokeMethod<Map>('overlayStatus');
    return (r?['active'] as bool?) ?? false;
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
      return null;
    });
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
