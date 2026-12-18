import 'dart:convert';
import 'dart:io' show InternetAddress, InternetAddressType;
import 'location_service.dart';
import 'network_diagnostics.dart' show IpResult, parseCloudflareTrace, sameIp;
import 'webview_ip_probe.dart';

/// True bila [raw] adalah alamat IP publik (bukan loopback, link-local,
/// jaringan pribadi, CGNAT, atau multicast). Dipakai untuk memutuskan apakah
/// "IP perangkat" di Setting profil bisa dijadikan kunci IP.
bool isPublicIp(String raw) {
  final a = InternetAddress.tryParse(raw.trim());
  if (a == null) return false;
  if (a.isLoopback || a.isLinkLocal || a.isMulticast) return false;
  final b = a.rawAddress;
  if (a.type == InternetAddressType.IPv4) {
    if (b.length != 4) return false;
    if (b[0] == 0 || b[0] >= 224) return false; // 0.0.0.0/8, multicast, reserved
    if (b[0] == 10) return false;
    if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return false;
    if (b[0] == 192 && b[1] == 168) return false;
    if (b[0] == 100 && b[1] >= 64 && b[1] <= 127) return false; // CGNAT
    if (b[0] == 169 && b[1] == 254) return false;
    return true;
  }
  if (b.length != 16) return false;
  if ((b[0] & 0xFE) == 0xFC) return false; // fc00::/7 (ULA)
  if (b.every((x) => x == 0)) return false;
  return true;
}

/// IP kunci yang berlaku untuk sesi WebView. Kunci dipakai hanya bila profil
/// perangkat lengkap dan tidak ada skenario aktif (IP keluar skenario memang
/// IP proxy). Nilai ini harus SAMA untuk pemeriksaan awal dan untuk proxy
/// cadangan saat failover, supaya cadangan tidak bisa melewati kunci.
String lockIpFor({
  required bool scenarioActive,
  required bool deviceComplete,
  required String deviceIp,
}) =>
    (!scenarioActive && deviceComplete) ? deviceIp : '';

enum GuardLevel { ok, warn, block }

/// Hasil pemeriksaan IP keluar sebelum halaman dimuat.
class IpGuardVerdict {
  final GuardLevel level;
  final List<String> messages;
  final String? exitIp;
  final String? exitCountry;

  const IpGuardVerdict({
    required this.level,
    this.messages = const [],
    this.exitIp,
    this.exitCountry,
  });

  static const idle = IpGuardVerdict(level: GuardLevel.ok);

  /// False = halaman TIDAK boleh dimuat (gagal tertutup).
  bool get allow => level != GuardLevel.block;
  String get text => messages.join('\n');
}

/// Memutuskan boleh/tidaknya memuat halaman, murni dari hasil pengukuran.
///
/// - Ada [proxy]: IP lewat proxy harus bisa diukur dan harus beda dari IP
///   langsung ([direct]); kalau tidak, proxy tidak bekerja dan IP asli bocor.
/// - [expectedIp] publik (kunci IP): IP keluar harus sama persis.
IpGuardVerdict evaluateIpGuard({
  required String proxy,
  IpResult? direct,
  IpResult? viaProxy,
  String expectedIp = '',
}) {
  final hasProxy = proxy.trim().isNotEmpty;
  final exit = hasProxy ? viaProxy : direct;
  final lock = isPublicIp(expectedIp);
  final msgs = <String>[];

  if (hasProxy && (viaProxy == null || !viaProxy.ok)) {
    msgs.add('Proxy tidak bisa dipakai atau IP keluar tidak bisa diukur'
        '${viaProxy?.error == null ? '' : ' (${viaProxy!.error})'}. '
        'Cek host:port, proxy mati, atau butuh login.');
  } else if (hasProxy &&
      direct != null &&
      direct.ok &&
      sameIp(direct.ip!, viaProxy!.ip!)) {
    msgs.add('Proxy tidak mengubah IP: situs tetap melihat IP asli '
        '${direct.ip}.');
  }

  if (lock) {
    if (exit == null || !exit.ok) {
      if (msgs.isEmpty) {
        msgs.add('IP keluar tidak bisa diukur, jadi kunci IP '
            '${expectedIp.trim()} tidak bisa dipastikan.');
      }
    } else if (!sameIp(exit.ip!, expectedIp)) {
      msgs.add('IP keluar ${exit.ip} berbeda dari IP kunci '
          '${expectedIp.trim()}.');
    }
  }

  if (msgs.isNotEmpty) {
    return IpGuardVerdict(
      level: GuardLevel.block,
      messages: msgs,
      exitIp: exit?.ok == true ? exit!.ip : null,
      exitCountry: exit?.country,
    );
  }
  final shown = exit != null && exit.ok
      ? 'IP keluar: ${exit.ip}${exit.country == null ? '' : ' (${exit.country})'}'
      : 'Tidak ada yang dijaga';
  return IpGuardVerdict(
    level: GuardLevel.ok,
    messages: [shown],
    exitIp: exit?.ok == true ? exit!.ip : null,
    exitCountry: exit?.country,
  );
}

/// IP keluar JARINGAN PONSEL tanpa proxy. Inilah IP yang dilihat aplikasi
/// native (WRT Droid dan aplikasi lain), karena proxy profil hanya berlaku di
/// WebView WRT Web. Lewat WebView tanpa proxy, jadi jalur jaringannya sama.
Future<IpResult> measureDeviceExitIp({
  Future<String> Function(String proxy)? trace,
}) async {
  final fetch = trace ?? fetchTraceViaWebView;
  try {
    return parseCloudflareTrace(await fetch(''));
  } on WebViewProbeException catch (e) {
    return IpResult(error: e.message);
  } catch (e) {
    return IpResult(error: '$e');
  }
}

/// IP keluar lewat proxy tertentu. WRT dikecualikan dari VPN penuh, jadi
/// pengukuran langsung selalu memperlihatkan IP asli. Mengukur lewat proxy
/// yang sama memperlihatkan IP yang dilihat aplikasi lain saat VPN penuh
/// memakainya.
Future<IpResult> measureDeviceExitIpViaProxy(String proxyRule) =>
    measureDeviceExitIp(trace: (_) => fetchTraceViaWebView(proxyRule));

/// Peringatan (bukan blokir) bila lokasi yang dipakai tidak cocok dengan
/// negara IP keluar. Hanya bisa dipastikan untuk Indonesia (kotak kasar);
/// negara lain -> null.
String? locationVsExitWarning(double lat, double lng, String? exitCountry) {
  final c = (exitCountry ?? '').trim().toUpperCase();
  if (c.isEmpty) return null;
  final inId = LocationService.inIndonesiaBox(lat, lng);
  if (inId && c != 'ID') {
    return 'Lokasi di Indonesia, tetapi IP keluar berasal dari $c. Situs bisa '
        'melihat ketidakcocokan ini.';
  }
  if (!inId && c == 'ID') {
    return 'Lokasi di luar Indonesia, tetapi IP keluar berasal dari Indonesia. '
        'Situs bisa melihat ketidakcocokan ini.';
  }
  return null;
}

/// Mengukur IP keluar lewat WebView lalu memutuskan. Urutannya penting:
/// IP langsung diukur SEBELUM proxy dipasang; setelah itu proxy dipasang
/// oleh [fetchTraceViaWebView] dan IP lewat proxy diukur.
///
/// Tidak ada proxy dan tidak ada kunci IP -> tidak ada yang dijaga, tanpa
/// permintaan jaringan. Dengan kunci IP, cukup SATU pengukuran (lewat proxy
/// bila ada); tanpa kunci IP, proxy dibandingkan dengan IP langsung.
Future<IpGuardVerdict> runIpGuard({
  required String proxy,
  String expectedIp = '',
  Future<String> Function(String proxy)? trace,
}) async {
  final p = proxy.trim();
  final lock = isPublicIp(expectedIp);
  if (p.isEmpty && !lock) return IpGuardVerdict.idle;
  final fetch = trace ?? fetchTraceViaWebView;

  Future<IpResult> measure(String px) async {
    try {
      return parseCloudflareTrace(await fetch(px));
    } on WebViewProbeException catch (e) {
      return IpResult(error: e.message);
    } catch (e) {
      return IpResult(error: '$e');
    }
  }

  IpResult? direct;
  IpResult? viaProxy;
  if (p.isNotEmpty && !lock) direct = await measure('');
  if (p.isNotEmpty) {
    viaProxy = await measure(p);
  } else {
    direct = await measure('');
  }
  return evaluateIpGuard(
    proxy: p,
    direct: direct,
    viaProxy: viaProxy,
    expectedIp: expectedIp,
  );
}

// ---------- Zona waktu mengikuti lokasi ----------

final _ianaRe = RegExp(r'^(UTC|[A-Za-z_]+(/[A-Za-z0-9_+\-]+)+)$');

/// Zona waktu sebuah titik: nama IANA, singkatan, dan offset saat ini (detik).
class TimezoneInfo {
  final String id;
  final String? abbreviation;
  final int? offsetSeconds;
  const TimezoneInfo(this.id, {this.abbreviation, this.offsetSeconds});
}

/// Ambil zona waktu dari balasan Open-Meteo (`timezone=auto`); null bila bukan
/// nama zona IANA yang masuk akal.
TimezoneInfo? parseOpenMeteoInfo(String body) {
  try {
    final j = jsonDecode(body.trim());
    if (j is! Map) return null;
    final tz = j['timezone'];
    if (tz is! String || !_ianaRe.hasMatch(tz)) return null;
    final abbr = j['timezone_abbreviation'];
    final off = j['utc_offset_seconds'];
    return TimezoneInfo(
      tz,
      abbreviation: abbr is String && abbr.length <= 8 ? abbr : null,
      offsetSeconds: off is num ? off.toInt() : null,
    );
  } catch (_) {
    return null;
  }
}

String? parseOpenMeteoTimezone(String body) => parseOpenMeteoInfo(body)?.id;

/// Cadangan offline untuk Indonesia (kasar, berdasar bujur): WIB/WITA/WIT.
/// Di luar kotak Indonesia -> null.
TimezoneInfo? idTimezoneInfo(double lat, double lng) {
  if (!LocationService.inIndonesiaBox(lat, lng)) return null;
  if (lng < 114.5) {
    return const TimezoneInfo('Asia/Jakarta',
        abbreviation: 'WIB', offsetSeconds: 25200);
  }
  if (lng < 127.0) {
    return const TimezoneInfo('Asia/Makassar',
        abbreviation: 'WITA', offsetSeconds: 28800);
  }
  return const TimezoneInfo('Asia/Jayapura',
      abbreviation: 'WIT', offsetSeconds: 32400);
}

String? idTimezoneForCoords(double lat, double lng) =>
    idTimezoneInfo(lat, lng)?.id;

/// Zona waktu untuk koordinat: Open-Meteo lewat WebView (jalur jaringan yang
/// sama dengan halaman, jadi proxy ikut berlaku), lalu cadangan offline.
Future<TimezoneInfo?> lookupTimezoneInfo(
  double lat,
  double lng, {
  String proxy = '',
  Future<String> Function(String url, String proxy)? fetchText,
}) async {
  final fetch = fetchText ??
      (u, p) => fetchTextViaWebView(u, p, timeout: const Duration(seconds: 8));
  try {
    final url = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': lat.toStringAsFixed(4),
      'longitude': lng.toStringAsFixed(4),
      'current': 'temperature_2m',
      'timezone': 'auto',
    }).toString();
    final info = parseOpenMeteoInfo(await fetch(url, proxy));
    if (info != null) return info;
  } catch (_) {}
  return idTimezoneInfo(lat, lng);
}

Future<String?> lookupTimezone(
  double lat,
  double lng, {
  String proxy = '',
  Future<String> Function(String url, String proxy)? fetchText,
}) async =>
    (await lookupTimezoneInfo(lat, lng, proxy: proxy, fetchText: fetchText))
        ?.id;
