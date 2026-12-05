import 'dart:async';
import 'dart:io';
import '../models/proxy_entry.dart';
import 'native_bridge.dart';
import 'network_diagnostics.dart' show IpResult, parseCloudflareTrace, sameIp;
import 'proxy_auth.dart';
import 'proxy_resolver.dart';
import 'webview_ip_probe.dart';

class ProxyHealth {
  final bool ok;
  final int? tcpMs;
  final int? traceMs;
  final String? ip;
  final String? country;
  final String? error;
  const ProxyHealth({
    required this.ok,
    this.tcpMs,
    this.traceMs,
    this.ip,
    this.country,
    this.error,
  });
}

/// Latensi sambungan TCP ke host:port proxy (ms); null bila gagal.
Future<int?> tcpLatency(String host, int port,
    {Duration timeout = const Duration(seconds: 5)}) async {
  final sw = Stopwatch()..start();
  try {
    final s = await Socket.connect(host, port, timeout: timeout);
    sw.stop();
    s.destroy();
    return sw.elapsedMilliseconds;
  } catch (_) {
    return null;
  }
}

/// Tes kesehatan satu proxy: TCP, lalu pemuatan trace Cloudflare LEWAT proxy
/// (termasuk login), dan perbandingan dengan IP langsung [directIp].
/// Mengubah proxy WebView global; panggil hanya saat tidak ada halaman hidup
/// yang memakai proxy lain (layar Manajer Proxy, atau awal WebViewScreen).
Future<ProxyHealth> testResolvedProxy(
  ResolvedProxy p, {
  String? directIp,
}) async {
  final tcp = await tcpLatency(p.host, p.port);
  if (tcp == null) {
    return const ProxyHealth(ok: false, error: 'host:port tidak bisa dihubungi');
  }
  ProxyAuth.use(p);
  final sw = Stopwatch()..start();
  try {
    final body = await fetchTraceViaWebView(p.rule);
    sw.stop();
    final r = parseCloudflareTrace(body);
    if (!r.ok) {
      return ProxyHealth(ok: false, tcpMs: tcp, error: r.error ?? 'IP tidak terbaca');
    }
    if (directIp != null && directIp.isNotEmpty && sameIp(directIp, r.ip!)) {
      return ProxyHealth(
        ok: false,
        tcpMs: tcp,
        traceMs: sw.elapsedMilliseconds,
        ip: r.ip,
        country: r.country,
        error: 'IP sama dengan IP langsung: proxy tidak mengubah IP',
      );
    }
    return ProxyHealth(
      ok: true,
      tcpMs: tcp,
      traceMs: sw.elapsedMilliseconds,
      ip: r.ip,
      country: r.country,
    );
  } on WebViewProbeException catch (e) {
    return ProxyHealth(ok: false, tcpMs: tcp, error: e.message);
  } catch (e) {
    return ProxyHealth(ok: false, tcpMs: tcp, error: '$e');
  } finally {
    ProxyAuth.clear();
  }
}

/// IP langsung (tanpa proxy), diukur lewat WebView setelah proxy dilepas.
Future<String?> measureDirectIp() async {
  await NativeBridge.clearWebProxy();
  try {
    final IpResult r = parseCloudflareTrace(await fetchTraceViaWebView(''));
    return r.ok ? r.ip : null;
  } catch (_) {
    return null;
  }
}
