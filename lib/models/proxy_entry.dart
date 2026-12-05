import 'dart:convert';

enum ProxyScheme { http, https, socks5 }

/// Kredensial proxy. TIDAK pernah masuk shared_preferences / JSON ekspor;
/// disimpan di flutter_secure_storage (lihat ProxyStore).
class ProxyCredentials {
  final String username;
  final String password;
  const ProxyCredentials(this.username, this.password);
  bool get isEmpty => username.isEmpty && password.isEmpty;
}

/// Satu proxy di daftar. Hanya data non-rahasia + hasil tes terakhir.
class ProxyEntry {
  final String id;
  final String name;
  final ProxyScheme scheme;
  final String host;
  final int port;
  final bool enabled;
  final bool hasAuth;

  // Hasil tes terakhir (disimpan agar daftar langsung informatif).
  final int? tcpMs;
  final int? traceMs;
  final bool? healthy;
  final DateTime? checkedAt;
  final String? exitIp;
  final String? exitCountry;
  final String? lastError;

  const ProxyEntry({
    required this.id,
    this.name = '',
    this.scheme = ProxyScheme.http,
    required this.host,
    required this.port,
    this.enabled = true,
    this.hasAuth = false,
    this.tcpMs,
    this.traceMs,
    this.healthy,
    this.checkedAt,
    this.exitIp,
    this.exitCountry,
    this.lastError,
  });

  String get _hostPart => host.contains(':') ? '[$host]' : host;

  /// String aturan proxy untuk WebView (androidx ProxyConfig).
  /// HTTP tetap `host:port` (kompatibel dengan format lama).
  String get rule => scheme == ProxyScheme.http
      ? '$_hostPart:$port'
      : '${scheme.name}://$_hostPart:$port';

  String get label => name.trim().isEmpty ? '$_hostPart:$port' : name.trim();

  ProxyEntry copyWith({
    String? name,
    ProxyScheme? scheme,
    String? host,
    int? port,
    bool? enabled,
    bool? hasAuth,
    int? tcpMs,
    int? traceMs,
    bool? healthy,
    DateTime? checkedAt,
    String? exitIp,
    String? exitCountry,
    String? lastError,
    bool clearHealth = false,
  }) =>
      ProxyEntry(
        id: id,
        name: name ?? this.name,
        scheme: scheme ?? this.scheme,
        host: host ?? this.host,
        port: port ?? this.port,
        enabled: enabled ?? this.enabled,
        hasAuth: hasAuth ?? this.hasAuth,
        tcpMs: clearHealth ? null : (tcpMs ?? this.tcpMs),
        traceMs: clearHealth ? null : (traceMs ?? this.traceMs),
        healthy: clearHealth ? null : (healthy ?? this.healthy),
        checkedAt: clearHealth ? null : (checkedAt ?? this.checkedAt),
        exitIp: clearHealth ? null : (exitIp ?? this.exitIp),
        exitCountry: clearHealth ? null : (exitCountry ?? this.exitCountry),
        lastError: clearHealth ? null : (lastError ?? this.lastError),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'scheme': scheme.name,
        'host': host,
        'port': port,
        'enabled': enabled,
        'hasAuth': hasAuth,
        if (tcpMs != null) 'tcpMs': tcpMs,
        if (traceMs != null) 'traceMs': traceMs,
        if (healthy != null) 'healthy': healthy,
        if (checkedAt != null) 'checkedAt': checkedAt!.toIso8601String(),
        if (exitIp != null) 'exitIp': exitIp,
        if (exitCountry != null) 'exitCountry': exitCountry,
        if (lastError != null) 'lastError': lastError,
      };

  factory ProxyEntry.fromJson(Map<String, dynamic> j) => ProxyEntry(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        scheme: ProxyScheme.values.firstWhere(
          (s) => s.name == j['scheme'],
          orElse: () => ProxyScheme.http,
        ),
        host: j['host'] as String? ?? '',
        port: (j['port'] as num?)?.toInt() ?? 0,
        enabled: j['enabled'] as bool? ?? true,
        hasAuth: j['hasAuth'] as bool? ?? false,
        tcpMs: (j['tcpMs'] as num?)?.toInt(),
        traceMs: (j['traceMs'] as num?)?.toInt(),
        healthy: j['healthy'] as bool?,
        checkedAt: DateTime.tryParse(j['checkedAt'] as String? ?? ''),
        exitIp: j['exitIp'] as String?,
        exitCountry: j['exitCountry'] as String?,
        lastError: j['lastError'] as String?,
      );

  static String encodeList(List<ProxyEntry> l) =>
      jsonEncode(l.map((e) => e.toJson()).toList());

  static List<ProxyEntry> decodeList(String? s) {
    if (s == null || s.isEmpty) return [];
    try {
      final d = jsonDecode(s);
      if (d is! List) return [];
      return d
          .whereType<Map>()
          .map((m) => ProxyEntry.fromJson(Map<String, dynamic>.from(m)))
          .where((e) => e.id.isNotEmpty && e.host.isNotEmpty && e.port > 0)
          .toList();
    } catch (_) {
      return [];
    }
  }
}

/// Hasil urai teks proxy.
class ParsedProxy {
  final ProxyScheme scheme;
  final String host;
  final int port;
  final ProxyCredentials? credentials;
  const ParsedProxy(this.scheme, this.host, this.port, this.credentials);
}

final _proxyRe = RegExp(
    r'^(?:(https?|socks5h?|socks5)://)?(?:([^:@/\s]*):([^@/\s]*)@)?(\[[0-9a-fA-F:]+\]|[a-zA-Z0-9._-]+):(\d{1,5})$');

/// Mengurai `host:port`, `skema://host:port`, dan `user:pass@host:port`
/// (dengan atau tanpa skema). `socks5h` dianggap `socks5`. Tidak valid -> null.
ParsedProxy? parseProxyText(String raw) {
  final m = _proxyRe.firstMatch(raw.trim());
  if (m == null) return null;
  final port = int.tryParse(m.group(5)!);
  if (port == null || port < 1 || port > 65535) return null;
  final sch = (m.group(1) ?? 'http').toLowerCase();
  final scheme = sch.startsWith('socks')
      ? ProxyScheme.socks5
      : (sch == 'https' ? ProxyScheme.https : ProxyScheme.http);
  var host = m.group(4)!;
  if (host.startsWith('[')) host = host.substring(1, host.length - 1);
  final u = m.group(2);
  final pw = m.group(3);
  final creds = (u != null && u.isNotEmpty)
      ? ProxyCredentials(Uri.decodeComponent(u), Uri.decodeComponent(pw ?? ''))
      : null;
  return ParsedProxy(scheme, host, port, creds);
}
