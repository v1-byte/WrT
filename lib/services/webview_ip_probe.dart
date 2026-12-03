import 'dart:async';
import 'dart:convert';
import 'package:webview_flutter/webview_flutter.dart';
import 'native_bridge.dart';

/// Galat saat mengukur lewat WebView (proxy gagal diterapkan, halaman gagal
/// dimuat, atau timeout).
class WebViewProbeException implements Exception {
  final String message;
  const WebViewProbeException(this.message);

  @override
  String toString() => message;
}

/// Android mengembalikan hasil JS sebagai string berkode JSON
/// (mis. `"ip=1.2.3.4\nloc=ID"` lengkap dengan tanda kutip), platform lain
/// mengembalikan teks mentah. Fungsi ini menormalkan keduanya.
String decodeJsResult(Object raw) {
  final s = raw.toString();
  if (s.length >= 2 && s.startsWith('"') && s.endsWith('"')) {
    try {
      final d = jsonDecode(s);
      if (d is String) return d;
    } catch (_) {}
  }
  return s;
}

/// Memuat halaman trace Cloudflare lewat WebView tanpa tampilan (headless)
/// dan mengembalikan teksnya. Jika [proxy] tidak kosong, proxy diterapkan ke
/// semua WebView app lebih dulu; bila gagal diterapkan, pemuatan DIBATALKAN
/// supaya IP asli tidak terpakai diam-diam.
///
/// Proxy sengaja tidak dilepas sesudahnya: panel diagnosa bisa dibuka dari
/// WebViewScreen yang sedang memakai proxy yang sama, dan melepasnya di sini
/// akan membuat halaman itu bocor. WebViewScreen yang mengatur siklus
/// hidup proxy.
Future<String> fetchTraceViaWebView(
  String proxy, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final p = proxy.trim();
  if (p.isNotEmpty) {
    final ok = await NativeBridge.setWebProxy(p);
    if (!ok) {
      throw const WebViewProbeException(
          'proxy tidak dapat diterapkan ke WebView');
    }
  }

  final done = Completer<String>();
  final controller = WebViewController();
  await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
  await controller.setNavigationDelegate(NavigationDelegate(
    onPageFinished: (_) async {
      if (done.isCompleted) return;
      try {
        final raw = await controller.runJavaScriptReturningResult(
            'document.body ? document.body.innerText : ""');
        if (!done.isCompleted) done.complete(decodeJsResult(raw));
      } catch (e) {
        if (!done.isCompleted) {
          done.completeError(WebViewProbeException('gagal membaca halaman: $e'));
        }
      }
    },
    onWebResourceError: (err) {
      if (err.isForMainFrame == false) return;
      if (!done.isCompleted) {
        done.completeError(WebViewProbeException(err.description));
      }
    },
  ));

  await controller.clearCache();
  await controller.loadRequest(Uri.parse('https://www.cloudflare.com/cdn-cgi/trace'));
  try {
    return await done.future.timeout(timeout);
  } on TimeoutException {
    throw const WebViewProbeException('timeout');
  } finally {
    // Lepas halaman supaya WebView tidak terus bekerja di latar.
    unawaited(controller.loadRequest(Uri.parse('about:blank')));
  }
}
