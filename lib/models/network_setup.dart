import 'dart:convert';
import 'dart:io' show InternetAddress;
import 'dns_catalog.dart';
import 'proxy_entry.dart';

/// webview = tanpa VPN (proxy hanya untuk WRT Web); vpn = VPN lokal.
enum NetworkMode { webview, vpn }

/// Pengaturan jaringan pengguna: mode, proxy pilihan (dari Daftar proxy), dan
/// DNS publik. Disimpan di SharedPreferences (tanpa rahasia).
class NetworkSetup {
  final NetworkMode mode;

  /// Id entri di Daftar proxy; kosong = tanpa proxy.
  final String proxyId;

  /// Id preset di [kDnsPresets], [kDnsCustomId], atau kosong (tanpa DNS).
  final String dnsPresetId;
  final String dnsPrimary;
  final String dnsSecondary;

  /// Blokir iklan/pelacak melalui resolver DNS AdGuard (memerlukan DNS aktif).
  final bool adBlockEnabled;

  const NetworkSetup({
    this.mode = NetworkMode.webview,
    this.proxyId = '',
    this.dnsPresetId = 'cloudflare',
    this.dnsPrimary = '1.1.1.1',
    this.dnsSecondary = '1.0.0.1',
    this.adBlockEnabled = false,
  });

  static const defaults = NetworkSetup();

  NetworkSetup copyWith({
    NetworkMode? mode,
    String? proxyId,
    String? dnsPresetId,
    String? dnsPrimary,
    String? dnsSecondary,
    bool? adBlockEnabled,
  }) =>
      NetworkSetup(
        mode: mode ?? this.mode,
        proxyId: proxyId ?? this.proxyId,
        dnsPresetId: dnsPresetId ?? this.dnsPresetId,
        dnsPrimary: dnsPrimary ?? this.dnsPrimary,
        dnsSecondary: dnsSecondary ?? this.dnsSecondary,
        adBlockEnabled: adBlockEnabled ?? this.adBlockEnabled,
      );

  /// Menetapkan DNS dari preset.
  NetworkSetup withPreset(DnsPreset p) => copyWith(
        dnsPresetId: p.id,
        dnsPrimary: p.primary,
        dnsSecondary: p.secondary,
      );

  /// Daftar server DNS yang valid (utama dulu); kosong bila belum diisi.
  List<String> get dnsServers => [
        if (dnsAddressError(dnsPrimary) == null && dnsPrimary.trim().isNotEmpty)
          dnsPrimary.trim(),
        if (dnsAddressError(dnsSecondary) == null &&
            dnsSecondary.trim().isNotEmpty)
          dnsSecondary.trim(),
      ];

  /// Galat pengaturan DNS; null bila siap diterapkan. Mode VPN mewajibkan DNS.
  String? get dnsError {
    final a = dnsAddressError(dnsPrimary, required: mode == NetworkMode.vpn);
    if (a != null) return a;
    final b = dnsAddressError(dnsSecondary);
    if (b != null) return 'DNS cadangan: $b';
    if (dnsSecondary.trim().isNotEmpty && dnsPrimary.trim().isEmpty) {
      return 'Isi DNS utama sebelum DNS cadangan';
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'proxyId': proxyId,
        'dnsPresetId': dnsPresetId,
        'dnsPrimary': dnsPrimary,
        'dnsSecondary': dnsSecondary,
        'adBlockEnabled': adBlockEnabled,
      };

  factory NetworkSetup.fromJson(Map<String, dynamic> j) => NetworkSetup(
        mode: NetworkMode.values.firstWhere(
          (m) => m.name == j['mode'],
          orElse: () => NetworkMode.webview,
        ),
        proxyId: j['proxyId'] as String? ?? '',
        dnsPresetId: j['dnsPresetId'] as String? ?? '',
        dnsPrimary: j['dnsPrimary'] as String? ?? '',
        dnsSecondary: j['dnsSecondary'] as String? ?? '',
        adBlockEnabled: j['adBlockEnabled'] as bool? ?? false,
      );

  String toJsonString() => jsonEncode(toJson());

  static NetworkSetup fromJsonString(String? s) {
    if (s == null || s.isEmpty) return defaults;
    try {
      final d = jsonDecode(s);
      if (d is Map) return NetworkSetup.fromJson(Map<String, dynamic>.from(d));
    } catch (_) {}
    return defaults;
  }
}

/// Alasan proxy [e] tidak bisa dipasang sebagai proxy sistem lewat VPN lokal;
/// null bila bisa. Proxy sistem Android hanya mengenal proxy HTTP tanpa login.
String? vpnProxyProblem(ProxyEntry e) {
  if (e.scheme != ProxyScheme.http) {
    return 'Proxy sistem Android hanya mendukung proxy HTTP '
        '(${e.scheme.name.toUpperCase()} tidak bisa dipasang sebagai proxy sistem).';
  }
  if (e.hasAuth) {
    return 'Proxy sistem Android tidak mendukung proxy berlogin '
        '(hanya berlaku di WRT Web).';
  }
  return null;
}

/// Tun2socks tersedia hanya bila proxy aktif memakai upstream SOCKS5.
bool usesTun2SocksFullTunnel(ProxyEntry? e) =>
    e != null && e.enabled && e.scheme == ProxyScheme.socks5;

/// Proxy terbaik yang sudah dites sehat dan negara exit IP-nya cocok dengan
/// lokasi target. Dalam mode VPN hanya SOCKS5 yang dapat mengirim seluruh rute.
/// Mengembalikan null bila tidak ada kecocokan yang sudah terverifikasi.
ProxyEntry? bestProxyForCountry(
  Iterable<ProxyEntry> entries, {
  required String countryCode,
  required NetworkMode mode,
}) {
  final code = countryCode.trim().toUpperCase();
  if (!RegExp(r'^[A-Z]{2}$').hasMatch(code)) return null;
  final now = DateTime.now();
  final matches = entries.where((e) {
    final ip = e.exitIp?.trim() ?? '';
    final checkedAt = e.checkedAt;
    final age = checkedAt == null ? null : now.difference(checkedAt);
    return e.enabled &&
        e.healthy == true &&
        age != null &&
        !age.isNegative &&
        age <= const Duration(hours: 24) &&
        InternetAddress.tryParse(ip) != null &&
        e.exitCountry?.trim().toUpperCase() == code &&
        (mode != NetworkMode.vpn || usesTun2SocksFullTunnel(e));
  }).toList()
    ..sort((a, b) {
      final aLatency = a.traceMs ?? a.tcpMs ?? 0x7fffffff;
      final bLatency = b.traceMs ?? b.tcpMs ?? 0x7fffffff;
      final byLatency = aLatency.compareTo(bLatency);
      return byLatency != 0 ? byLatency : a.label.compareTo(b.label);
    });
  return matches.isEmpty ? null : matches.first;
}

/// Hasil "Terapkan": apa yang berlaku dan apa yang tidak, dalam kalimat biasa.
class NetworkApplyResult {
  final List<String> done;
  final List<String> notes;
  final bool ok;
  const NetworkApplyResult({
    required this.ok,
    this.done = const [],
    this.notes = const [],
  });
}
