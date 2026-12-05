import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../models/identity_profile.dart';
import '../models/proxy_entry.dart';
import '../models/saved_location.dart';
import 'fingerprint_script.dart';
import 'ip_guard.dart' show lookupTimezoneInfo;
import 'leak_check.dart';
import 'locale_map.dart';
import 'native_bridge.dart';
import 'network_diagnostics.dart' show IpResult, parseCloudflareTrace, sameIp;
import 'proxy_auth.dart';
import 'proxy_resolver.dart';
import 'webview_ip_probe.dart';

/// Yang dipakai WRT Web sekarang: profil (sudah digabung Setting profil) dan
/// lokasi. Skor kebocoran menguji persis konfigurasi ini.
class LeakProbeConfig {
  final IdentityProfile profile;
  final ActiveLocation? location;
  final List<ProxyEntry> proxies;
  final Map<String, ProxyCredentials> credentials;
  final bool failover;

  const LeakProbeConfig({
    required this.profile,
    required this.location,
    required this.proxies,
    required this.credentials,
    required this.failover,
  });
}

const _blankPage =
    '<!doctype html><html><head><meta charset="utf-8"><title>wrt</title></head>'
    '<body>wrt</body></html>';

/// Dijalankan setelah skrip penyamaran; hasilnya dikirim ke handler `wrtLeak`.
String leakProbeScript({required bool testGeo}) => '''
(async function () {
  var out = {};
  try { out.tz = Intl.DateTimeFormat().resolvedOptions().timeZone; } catch (e) {}
  try { out.offset = new Date().getTimezoneOffset(); } catch (e) {}
  try {
    out.lang = navigator.language;
    out.langs = Array.prototype.slice.call(navigator.languages || []);
  } catch (e) {}
  function rtc() {
    return new Promise(function (resolve) {
      var res = { available: true, candidates: [], timedOut: false };
      var Ctor = window.RTCPeerConnection || window.webkitRTCPeerConnection;
      if (!Ctor) { res.available = false; return resolve(res); }
      var pc;
      try {
        pc = new Ctor({ iceServers: [
          { urls: 'stun:stun.l.google.com:19302' },
          { urls: 'stun:stun.cloudflare.com:3478' }
        ] });
      } catch (e) {
        res.available = false;
        res.error = String((e && e.message) || e);
        return resolve(res);
      }
      var finished = false;
      function finish(t) {
        if (finished) return;
        finished = true;
        res.timedOut = !!t;
        try { pc.close(); } catch (e) {}
        resolve(res);
      }
      try { pc.createDataChannel('x'); } catch (e) {}
      pc.onicecandidate = function (ev) {
        if (!ev || !ev.candidate) { finish(false); return; }
        if (ev.candidate.candidate) res.candidates.push(ev.candidate.candidate);
      };
      try {
        pc.createOffer().then(function (o) { return pc.setLocalDescription(o); })
          .catch(function (e) { res.error = String((e && e.message) || e); finish(false); });
      } catch (e) { res.error = String((e && e.message) || e); finish(false); }
      setTimeout(function () { finish(true); }, 5000);
    });
  }
  function geo() {
    return new Promise(function (resolve) {
      if (!navigator.geolocation) return resolve({ state: 'unavailable' });
      var done = false;
      var t = setTimeout(function () { if (!done) { done = true; resolve({ state: 'timeout' }); } }, 6000);
      try {
        navigator.geolocation.getCurrentPosition(function (p) {
          if (done) return; done = true; clearTimeout(t);
          resolve({ state: 'ok', lat: p.coords.latitude, lng: p.coords.longitude, acc: p.coords.accuracy });
        }, function (e) {
          if (done) return; done = true; clearTimeout(t);
          resolve({ state: (e && e.code === 1) ? 'denied' : ((e && e.code === 3) ? 'timeout' : 'error') });
        }, { timeout: 5000, maximumAge: 0, enableHighAccuracy: false });
      } catch (e) { clearTimeout(t); resolve({ state: 'error' }); }
    });
  }
  var r = await Promise.all([rtc(), ${testGeo ? 'geo()' : "Promise.resolve({ state: 'untested' })"}]);
  out.rtc = r[0];
  out.geo = r[1];
  window.flutter_inappwebview.callHandler('wrtLeak', JSON.stringify(out));
})();
''';

typedef TraceFetcher = Future<String> Function(String proxy);

Future<IpResult> _measure(String proxy, TraceFetcher fetch) async {
  try {
    return parseCloudflareTrace(await fetch(proxy));
  } on WebViewProbeException catch (e) {
    return IpResult(error: e.message);
  } catch (e) {
    return IpResult(error: '$e');
  }
}

/// Hasil memilih proxy untuk pengujian.
class ProxyProbeResult {
  final ResolvedProxy? chosen;
  final IpResult? exit;
  final bool requiredFailed;
  final String? error;
  const ProxyProbeResult({this.chosen, this.exit, this.requiredFailed = false, this.error});
}

/// Murni terhadap [fetch]: coba kandidat berurutan. Kandidat yang IP-nya
/// berbeda dari [direct] dipakai. Bila tak ada, kandidat yang terukur tetapi
/// IP-nya sama dilaporkan apa adanya (proxy tidak bekerja), dan bila semua
/// gagal diukur, [ProxyProbeResult.requiredFailed] menyala.
Future<ProxyProbeResult> probeProxies(
  ProxyPlan plan,
  IpResult direct,
  TraceFetcher fetch, {
  void Function(ResolvedProxy? p)? onUse,
}) async {
  if (plan.candidates.isEmpty) {
    return ProxyProbeResult(
      exit: plan.required ? null : direct,
      requiredFailed: plan.required,
      error: plan.required ? 'tidak ada proxy aktif' : null,
    );
  }
  ResolvedProxy? sameIpProxy;
  IpResult? sameIpResult;
  String? lastError;
  for (final c in plan.candidates) {
    onUse?.call(c);
    final r = await _measure(c.rule, fetch);
    if (r.ok && !(direct.ok && sameIp(direct.ip!, r.ip!))) {
      return ProxyProbeResult(chosen: c, exit: r);
    }
    if (r.ok) {
      sameIpProxy ??= c;
      sameIpResult ??= r;
    } else {
      lastError = r.error;
    }
  }
  if (sameIpProxy != null) {
    return ProxyProbeResult(chosen: sameIpProxy, exit: sameIpResult);
  }
  return ProxyProbeResult(requiredFailed: true, error: lastError);
}

/// Menjalankan semua pengukuran lalu mengembalikan masukan penilaian.
/// Proxy WebView dilepas lagi di akhir (WebViewScreen yang mengatur siklus
/// hidupnya saat menjelajah).
Future<LeakInputs> runLeakProbe(
  LeakProbeConfig cfg, {
  void Function(String step)? onStep,
  TraceFetcher? trace,
}) async {
  final fetch = trace ?? fetchTraceViaWebView;
  try {
    // 1. IP asli (tanpa proxy)
    onStep?.call('Mengukur IP asli…');
    await NativeBridge.clearWebProxy();
    ProxyAuth.clear();
    final direct = await _measure('', fetch);

    // 2. IP lewat proxy profil
    final plan = buildProxyPlan(
      profile: cfg.profile,
      entries: cfg.proxies,
      credentials: cfg.credentials,
      failover: cfg.failover,
    );
    if (plan.candidates.isNotEmpty) onStep?.call('Mengukur IP lewat proxy…');
    final pr = await probeProxies(plan, direct, fetch, onUse: ProxyAuth.use);
    ProxyAuth.use(pr.chosen);
    final proxyRule = pr.chosen?.rule ?? '';
    if (pr.chosen != null) {
      // Pastikan proxy yang dipilih yang terpasang untuk uji halaman.
      await NativeBridge.setWebProxy(pr.chosen!.rule);
    } else {
      // Jangan biarkan sisa proxy gagal terpasang untuk uji halaman.
      await NativeBridge.clearWebProxy();
    }

    // 3. Nilai yang seharusnya terlihat situs (sama seperti WebViewScreen)
    onStep?.call('Mencocokkan zona waktu dan bahasa…');
    var profile = cfg.profile;
    String? expTz = profile.timezone;
    int? expOff;
    final loc = cfg.location;
    if (loc != null) {
      final tz = await lookupTimezoneInfo(loc.lat, loc.lng, proxy: proxyRule);
      if (tz != null) {
        expTz = tz.id;
        expOff = tz.offsetSeconds;
        profile = profile.copyWith(
          timezone: tz.id,
          language: localeForTimezone(tz.id) ?? profile.language,
        );
      }
    }

    // 4. DNS (konfigurasi) + zona asli perangkat
    onStep?.call('Membaca konfigurasi DNS…');
    final dnsMap = await NativeBridge.dnsInfo();
    final dns = DnsInfo.fromMap(dnsMap);
    final deviceTz = dnsMap['deviceTimezone'] is String ? dnsMap['deviceTimezone'] as String : null;

    // 5. Halaman uji: WebRTC, zona waktu, bahasa, geolokasi
    onStep?.call('Menguji WebRTC, zona waktu, bahasa, dan geolokasi…');
    final page = await _runPageProbe(profile, loc);

    return LeakInputs(
      direct: direct,
      exit: pr.exit,
      proxyRule: proxyRule,
      proxyRequiredFailed: pr.requiredFailed,
      proxyError: pr.error,
      webRtc: page?.$2,
      dns: dns,
      page: page?.$1,
      expected: ExpectedPersona(
        timezone: expTz,
        offsetSeconds: expOff,
        language: profile.language,
        lat: loc?.lat,
        lng: loc?.lng,
        accuracyM: loc?.accuracy ?? 10,
      ),
      deviceTimezone: deviceTz,
    );
  } finally {
    await NativeBridge.clearWebProxy();
    ProxyAuth.clear();
  }
}

Future<(PagePersona, WebRtcProbe)?> _runPageProbe(
  IdentityProfile profile,
  ActiveLocation? loc,
) async {
  UserScript at(String src) => UserScript(
        source: src,
        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        forMainFrameOnly: false,
      );
  final scripts = <UserScript>[
    at(FingerprintScript.build(profile)),
    if (loc != null) at(FingerprintScript.buildGeo(loc)),
  ];
  final ua = profile.effectiveUserAgent;
  final done = Completer<String>();
  final web = HeadlessInAppWebView(
    initialData: InAppWebViewInitialData(
      data: _blankPage,
      mimeType: 'text/html',
      encoding: 'utf-8',
      baseUrl: WebUri('https://wrt-leak-test.invalid/'),
    ),
    initialUserScripts: UnmodifiableListView(scripts),
    initialSettings: InAppWebViewSettings(
      javaScriptEnabled: true,
      cacheEnabled: false,
      clearCache: true,
      userAgent: ua.isEmpty ? null : ua,
      // Seperti WRT Web: izin lokasi native tidak pernah dibuka.
      geolocationEnabled: false,
    ),
    onReceivedHttpAuthRequest: proxyAuthHandler,
    onGeolocationPermissionsShowPrompt: (c, origin) async =>
        GeolocationPermissionShowPromptResponse(origin: origin, allow: false, retain: false),
    onWebViewCreated: (c) {
      c.addJavaScriptHandler(
        handlerName: 'wrtLeak',
        callback: (args) {
          if (args.isNotEmpty && !done.isCompleted) done.complete('${args.first}');
          return null;
        },
      );
    },
    onLoadStop: (c, _) async {
      try {
        await c.evaluateJavascript(source: leakProbeScript(testGeo: loc != null));
      } catch (_) {
        if (!done.isCompleted) done.completeError(const WebViewProbeException('gagal menjalankan uji halaman'));
      }
    },
    onReceivedError: (c, req, err) {
      if (req.isForMainFrame == false) return;
      if (!done.isCompleted) done.completeError(WebViewProbeException(err.description));
    },
  );
  try {
    await web.run();
    final raw = await done.future.timeout(const Duration(seconds: 16));
    final p = PagePersona.tryParse(raw);
    if (p == null) return null;
    final rtcMap = _rtcFromRaw(raw);
    return (p, rtcMap);
  } catch (_) {
    return null;
  } finally {
    try {
      await web.dispose();
    } catch (_) {}
  }
}

WebRtcProbe _rtcFromRaw(String raw) {
  try {
    final j = jsonDecode(raw);
    final r = j is Map ? j['rtc'] : null;
    if (r is Map) return WebRtcProbe.fromJson(Map<String, dynamic>.from(r));
  } catch (_) {}
  return const WebRtcProbe(available: true, timedOut: true);
}
