import 'dart:async';
import 'dart:convert';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'proxy_auth.dart';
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
}) =>
    fetchTextViaWebView(
      'https://www.cloudflare.com/cdn-cgi/trace',
      proxy,
      timeout: timeout,
    );

/// Sama seperti [fetchTraceViaWebView] tetapi untuk URL apa pun yang
/// mengembalikan teks/JSON (mis. geolokasi IP). Lewat WebView, jadi memakai
/// jalur jaringan yang sama dengan halaman web (proxy ikut berlaku, termasuk
/// login proxy lewat [ProxyAuth]).
Future<String> fetchTextViaWebView(
  String url,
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
  final web = HeadlessInAppWebView(
    initialUrlRequest: URLRequest(url: WebUri(url)),
    initialSettings: InAppWebViewSettings(
      javaScriptEnabled: true,
      cacheEnabled: false,
      clearCache: true,
    ),
    onReceivedHttpAuthRequest: proxyAuthHandler,
    onLoadStop: (c, _) async {
      if (done.isCompleted) return;
      try {
        final raw = await c.evaluateJavascript(
            source: 'document.body ? document.body.innerText : ""');
        if (!done.isCompleted) done.complete(decodeJsResult(raw ?? ''));
      } catch (e) {
        if (!done.isCompleted) {
          done.completeError(WebViewProbeException('gagal membaca halaman: $e'));
        }
      }
    },
    onReceivedError: (c, request, error) {
      if (request.isForMainFrame == false) return;
      if (!done.isCompleted) {
        done.completeError(WebViewProbeException(error.description));
      }
    },
  );
  try {
    await web.run();
    return await done.future.timeout(timeout);
  } on TimeoutException {
    throw const WebViewProbeException('timeout');
  } finally {
    try {
      await web.dispose();
    } catch (_) {}
  }
}
