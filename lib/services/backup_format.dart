import 'dart:convert';

import '../models/proxy_entry.dart';

/// Format cadangan profil + skenario + daftar proxy (versi 2).
/// Kata sandi proxy TIDAK PERNAH ikut: kredensial hanya ada di penyimpanan terenkripsi.
const kBackupVersion = 2;
const kBackupNote =
    'Kata sandi proxy tidak disertakan. Isi ulang di Manajer Proxy setelah memulihkan.';

/// Buang `user:pass@` dari string proxy profil (dengan atau tanpa skema).
/// `http://u:p@host:8080` -> `http://host:8080`; `u:p@host:8080` -> `host:8080`.
String stripProxyUserinfo(String v) {
  final t = v.trim();
  return t.replaceFirst(RegExp(r'^((?:[a-zA-Z][a-zA-Z0-9+.-]*://)?)[^/\s]*@'), r'$1');
}

/// Hanya data konfigurasi proxy. Tidak ada kredensial, hasil tes, atau IP keluar.
Map<String, dynamic> proxyToBackup(ProxyEntry p) => {
      'id': p.id,
      'name': p.name,
      'scheme': p.scheme.name,
      'host': p.host,
      'port': p.port,
      'enabled': p.enabled,
      'hasAuth': p.hasAuth,
      if (p.locName != null) 'locName': p.locName,
      if (p.lat != null) 'lat': p.lat,
      if (p.lng != null) 'lng': p.lng,
    };

/// Entri proxy dari cadangan. Null bila host atau port tidak valid.
/// Id kosong diberi [newId]. Skema tidak dikenal dianggap http.
ProxyEntry? proxyFromBackup(Map<String, dynamic> m, String Function() newId) {
  final host = (m['host'] ?? '').toString().trim();
  final rawPort = m['port'];
  final port = rawPort is num ? rawPort.toInt() : int.tryParse('$rawPort') ?? 0;
  if (host.isEmpty || port < 1 || port > 65535) return null;
  final id = (m['id'] ?? '').toString().trim();
  return ProxyEntry(
    id: id.isEmpty ? newId() : id,
    name: (m['name'] ?? '').toString(),
    scheme: ProxyScheme.values.asNameMap()[m['scheme']] ?? ProxyScheme.http,
    host: host,
    port: port,
    enabled: m['enabled'] is bool ? m['enabled'] as bool : true,
    hasAuth: m['hasAuth'] is bool ? m['hasAuth'] as bool : false,
    locName: m['locName'] is String ? m['locName'] as String : null,
    lat: m['lat'] is num ? (m['lat'] as num).toDouble() : null,
    lng: m['lng'] is num ? (m['lng'] as num).toDouble() : null,
  );
}

/// Aturan tunggal: tujuan proxy dianggap berubah bila host, port, atau skema
/// berbeda. Dipakai pratinjau dan impor supaya keduanya selalu sepakat.
/// Bila berubah, kredensial lama tidak boleh ikut ke tujuan baru.
bool proxyDestinationChanged(ProxyEntry old, ProxyEntry incoming) =>
    old.host != incoming.host ||
    old.port != incoming.port ||
    old.scheme != incoming.scheme;

/// Apa yang akan terjadi bila cadangan dipulihkan. Dihitung tanpa mengubah apa pun,
/// untuk dialog konfirmasi.
class BackupPreview {
  const BackupPreview({
    this.profilesNew = 0,
    this.profilesOverwrite = 0,
    this.scenariosNew = 0,
    this.scenariosOverwrite = 0,
    this.proxiesNew = 0,
    this.proxiesOverwrite = 0,
    this.proxiesCredentialsReset = 0,
    this.proxiesSkipped = 0,
  });
  final int profilesNew;
  final int profilesOverwrite;
  final int scenariosNew;
  final int scenariosOverwrite;
  final int proxiesNew;
  final int proxiesOverwrite;

  /// Proxy yang tujuannya berubah: kredensial tersimpannya akan dihapus.
  final int proxiesCredentialsReset;

  /// Entri proxy di cadangan yang host/port-nya tidak valid (dilewati).
  final int proxiesSkipped;

  int get profiles => profilesNew + profilesOverwrite;
  int get scenarios => scenariosNew + scenariosOverwrite;
  int get proxies => proxiesNew + proxiesOverwrite;
  int get overwrites => profilesOverwrite + scenariosOverwrite + proxiesOverwrite;
  bool get isEmpty => profiles + scenarios + proxies == 0;

  /// Teks untuk dialog konfirmasi.
  String get message {
    final b = StringBuffer();
    String line(String name, int n, int over) =>
        n == 0 ? '' : '\u2022 $n $name${over > 0 ? ' ($over menimpa yang sudah ada)' : ''}\n';
    b.write(line('profil', profiles, profilesOverwrite));
    b.write(line('skenario', scenarios, scenariosOverwrite));
    b.write(line('proxy', proxies, proxiesOverwrite));
    if (proxiesSkipped > 0) {
      b.write('\u2022 $proxiesSkipped proxy dilewati karena host atau port tidak valid\n');
    }
    if (proxiesCredentialsReset > 0) {
      b.write('\nPERINGATAN: $proxiesCredentialsReset proxy berubah tujuan '
          '(host, port, atau skema). Kata sandi tersimpannya akan DIHAPUS '
          'dan harus diisi ulang, supaya tidak terkirim ke server lain.\n');
    }
    if (overwrites > 0) {
      b.write('\nData lokal dengan id yang sama akan diganti isi cadangan.');
    }
    return b.toString().trimRight();
  }
}

/// Analisis cadangan tanpa menyentuh data. Melempar [FormatException] untuk
/// teks yang bukan cadangan, sama seperti impor sungguhan.
BackupPreview analyzeBackup(
  String raw, {
  required Set<String> profileIds,
  required Set<String> scenarioIds,
  required List<ProxyEntry> proxies,
}) {
  final decoded = jsonDecode(raw);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Format JSON tidak dikenali');
  }
  final list = decoded['profiles'];
  if (list is! List) throw const FormatException('Field profiles tidak ada');

  var pNew = 0, pOver = 0;
  for (final item in list) {
    if (item is! Map) continue;
    final id = item['id'];
    if (id is String && id.trim().isNotEmpty && profileIds.contains(id)) {
      pOver++;
    } else {
      pNew++;
    }
  }

  var sNew = 0, sOver = 0;
  final rawScen = decoded['scenarios'];
  if (rawScen is List) {
    for (final item in rawScen) {
      if (item is! Map) continue;
      final id = item['id'];
      if (id is! String || id.isEmpty) continue;
      scenarioIds.contains(id) ? sOver++ : sNew++;
    }
  }

  var xNew = 0, xOver = 0, xReset = 0, xSkip = 0;
  final rawProx = decoded['proxies'];
  if (rawProx is List) {
    var n = 0;
    for (final item in rawProx) {
      if (item is! Map) continue;
      final e = proxyFromBackup(Map<String, dynamic>.from(item), () => 'baru-${n++}');
      if (e == null) {
        xSkip++;
        continue;
      }
      final i = proxies.indexWhere((x) => x.id == e.id);
      if (i < 0) {
        xNew++;
      } else {
        xOver++;
        if (proxyDestinationChanged(proxies[i], e)) xReset++;
      }
    }
  }

  return BackupPreview(
    profilesNew: pNew,
    profilesOverwrite: pOver,
    scenariosNew: sNew,
    scenariosOverwrite: sOver,
    proxiesNew: xNew,
    proxiesOverwrite: xOver,
    proxiesCredentialsReset: xReset,
    proxiesSkipped: xSkip,
  );
}

/// Ringkasan hasil pemulihan, untuk pesan ke pengguna.
class BackupImportResult {
  const BackupImportResult({
    required this.profiles,
    required this.scenarios,
    required this.proxies,
    required this.proxiesNeedPassword,
    required this.scenariosMissingProxy,
    this.proxiesCredentialsReset = 0,
  });
  final int profiles;
  final int scenarios;
  final int proxies;
  final int proxiesNeedPassword;
  final int scenariosMissingProxy;

  /// Proxy yang host/port/skemanya berubah: kredensial lama dihapus.
  final int proxiesCredentialsReset;

  String get summary {
    final parts = <String>[
      '$profiles profil',
      if (scenarios > 0) '$scenarios skenario',
      if (proxies > 0) '$proxies proxy',
    ];
    final b = StringBuffer('Dipulihkan: ${parts.join(', ')}.');
    if (proxiesNeedPassword > 0) {
      b.write(' $proxiesNeedPassword proxy perlu kata sandi lagi di Manajer Proxy.');
    }
    if (proxiesCredentialsReset > 0) {
      b.write(' $proxiesCredentialsReset proxy berubah tujuan, kredensial lamanya dihapus demi keamanan.');
    }
    if (scenariosMissingProxy > 0) {
      b.write(' $scenariosMissingProxy skenario memakai proxy yang tidak ada di cadangan.');
    }
    return b.toString();
  }
}
