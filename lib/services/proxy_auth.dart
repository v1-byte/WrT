import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../models/proxy_entry.dart';
import 'proxy_resolver.dart';

/// Kredensial proxy yang sedang aktif, dipakai semua WebView app (halaman,
/// probe tanpa tampilan). Hanya di memori.
///
/// Jawaban hanya diberikan bila tantangan otentikasi datang dari host:port
/// proxy aktif, dan hanya sekali per tantangan: situs lain yang meminta
/// login tidak pernah menerima kata sandi proxy.
class ProxyAuth {
  static String _host = '';
  static int _port = 0;
  static ProxyCredentials? _creds;

  static void use(ResolvedProxy? p) {
    _host = p?.host.toLowerCase() ?? '';
    _port = p?.port ?? 0;
    _creds = p?.credentials;
  }

  static void clear() => use(null);

  /// Murni, untuk tes: apakah tantangan ini boleh dijawab dengan kredensial?
  static bool shouldAnswer(String host, int? port, int previousFailures) {
    final c = _creds;
    if (c == null || c.isEmpty || _host.isEmpty) return false;
    if (previousFailures > 0) return false; // kredensial salah: jangan ulangi
    return host.toLowerCase() == _host && (port == null || port == _port);
  }
}

/// Pasang di `onReceivedHttpAuthRequest` setiap InAppWebView / Headless.
Future<HttpAuthResponse?> proxyAuthHandler(
  InAppWebViewController controller,
  URLAuthenticationChallenge challenge,
) async {
  if (challenge is! HttpAuthenticationChallenge) {
    return HttpAuthResponse(action: HttpAuthResponseAction.CANCEL);
  }
  final ps = challenge.protectionSpace;
  if (ProxyAuth.shouldAnswer(ps.host, ps.port, challenge.previousFailureCount)) {
    final c = ProxyAuth._creds!;
    return HttpAuthResponse(
      username: c.username,
      password: c.password,
      action: HttpAuthResponseAction.PROCEED,
      permanentPersistence: false,
    );
  }
  return HttpAuthResponse(action: HttpAuthResponseAction.CANCEL);
}
