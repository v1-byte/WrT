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

  static void _ensureHandler() {
    if (_handlerSet) return;
    _handlerSet = true;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'onSharedUrl' && call.arguments is String) {
        onSharedUrl?.call(call.arguments as String);
      }
      return null;
    });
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
}
