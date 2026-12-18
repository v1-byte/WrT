import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'net_route.dart';

/// Pembaruan dari GitHub Releases untuk distribusi sideload.
/// Aman secara bawaan: APK tidak dipasang bila SHA-256 tidak tersedia atau
/// tidak cocok, dan Android sendiri menolak APK yang tanda tangannya berbeda
/// dari app terpasang.

final _repoRe = RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$');
bool validRepo(String r) {
  if (!_repoRe.hasMatch(r) || r == 'OWNER/wrt_flutter') return false;
  return r.split('/').every((part) => part != '.' && part != '..');
}

/// "v1.15.0+31" -> [1,15,0,31]. null bila tidak terbaca.
List<int>? parseVersion(String s) {
  var t = s.trim();
  if (t.startsWith('v') || t.startsWith('V')) t = t.substring(1);
  t = t.split('-').first; // buang -beta dst.
  final parts = t.split('+');
  final core = parts.first.split('.');
  if (core.isEmpty || core.length > 4) return null;
  final out = <int>[];
  for (final c in core) {
    final n = int.tryParse(c);
    if (n == null || n < 0) return null;
    out.add(n);
  }
  while (out.length < 3) {
    out.add(0);
  }
  out.add(parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0);
  return out.take(4).toList();
}

int compareVersions(List<int> a, List<int> b) {
  for (var i = 0; i < 4; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x < y ? -1 : 1;
  }
  return 0;
}

class ReleaseInfo {
  final String tag;
  final String name;
  final String notes;
  final bool prerelease;
  final String assetName;
  final Uri assetUrl;
  final int size;

  /// SHA-256 heksadesimal huruf kecil; null bila rilis tidak menyediakannya.
  final String? sha256;

  const ReleaseInfo({
    required this.tag,
    required this.name,
    required this.notes,
    required this.prerelease,
    required this.assetName,
    required this.assetUrl,
    required this.size,
    this.sha256,
  });
}

bool _trustedHost(Uri u) {
  final h = u.host.toLowerCase();
  return u.scheme == 'https' &&
      (h == 'github.com' || h.endsWith('.github.com') || h.endsWith('.githubusercontent.com'));
}

final _hex64 = RegExp(r'\b[0-9a-fA-F]{64}\b');

/// Memilih APK dan SHA-256-nya dari JSON rilis GitHub. Urutan sumber hash:
/// field `digest` aset ("sha256:…"), lalu baris di catatan rilis yang memuat
/// nama APK. [abi] mis. "arm64" memilih APK split yang cocok.
ReleaseInfo? parseRelease(Map<String, dynamic> j, {String? abi}) {
  final tag = j['tag_name'];
  if (tag is! String || parseVersion(tag) == null) return null;
  final assets = (j['assets'] is List) ? (j['assets'] as List).whereType<Map>().toList() : <Map>[];
  final apks = assets.where((a) => '${a['name']}'.toLowerCase().endsWith('.apk')).toList();
  if (apks.isEmpty) return null;
  Map pick = apks.first;
  if (abi != null) {
    for (final a in apks) {
      if ('${a['name']}'.toLowerCase().contains(abi.toLowerCase())) {
        pick = a;
        break;
      }
    }
  } else {
    for (final a in apks) {
      final n = '${a['name']}'.toLowerCase();
      if (n.contains('universal') || n.contains('release')) {
        pick = a;
        break;
      }
    }
  }
  final url = Uri.tryParse('${pick['browser_download_url']}');
  if (url == null || !_trustedHost(url)) return null;
  final name = '${pick['name']}';
  final notes = '${j['body'] ?? ''}';

  String? sha;
  final digest = '${pick['digest'] ?? ''}';
  if (digest.toLowerCase().startsWith('sha256:')) {
    final h = digest.substring(7).trim();
    if (_hex64.hasMatch(h)) sha = h.toLowerCase();
  }
  if (sha == null) {
    for (final line in notes.split('\n')) {
      if (line.contains(name)) {
        final m = _hex64.firstMatch(line);
        if (m != null) {
          sha = m.group(0)!.toLowerCase();
          break;
        }
      }
    }
  }
  return ReleaseInfo(
    tag: tag,
    name: '${j['name'] ?? tag}',
    notes: notes.length > 1500 ? '${notes.substring(0, 1500)}…' : notes,
    prerelease: j['prerelease'] == true,
    assetName: name,
    assetUrl: url,
    size: (pick['size'] as num?)?.toInt() ?? 0,
    sha256: sha,
  );
}

bool isNewer(String current, ReleaseInfo r) {
  final a = parseVersion(current);
  final b = parseVersion(r.tag);
  if (a == null || b == null) return false;
  return compareVersions(b, a) > 0;
}

/// Mengambil rilis terbaru lewat rute koneksi kecil (ikut proxy bila diatur).
Future<ReleaseInfo?> checkForUpdate(
  TextFetcher fetch, {
  required String repo,
  required String current,
  bool includePre = false,
  String? abi,
}) async {
  if (!validRepo(repo)) throw const FormatException('Repo GitHub belum diatur (format pemilik/nama).');
  final uri = includePre
      ? Uri.https('api.github.com', '/repos/$repo/releases', {'per_page': '5'})
      : Uri.https('api.github.com', '/repos/$repo/releases/latest');
  final body = await fetch(uri, headers: const {
    'Accept': 'application/vnd.github+json',
    'User-Agent': 'WRT-updater',
  });
  final j = jsonDecode(body);
  final candidates = <Map<String, dynamic>>[
    if (j is Map) Map<String, dynamic>.from(j),
    if (j is List) ...j.whereType<Map>().map((e) => Map<String, dynamic>.from(e)),
  ].where((m) => m['draft'] != true).toList();
  ReleaseInfo? best;
  for (final m in candidates) {
    final r = parseRelease(m, abi: abi);
    if (r == null) continue;
    if (best == null || compareVersions(parseVersion(r.tag)!, parseVersion(best.tag)!) > 0) best = r;
  }
  if (best == null || !isNewer(current, best)) return null;
  return best;
}

class UpdateVerifyException implements Exception {
  final String message;
  const UpdateVerifyException(this.message);
  @override
  String toString() => message;
}

/// SHA-256 sebuah berkas (streaming).
Future<String> sha256OfFile(File f) async =>
    (await sha256.bind(f.openRead()).first).toString();

/// Mengunduh [r] ke [dir] lalu memverifikasi. Berkas dihapus bila hash tidak
/// cocok. Menolak bila rilis tidak menyertakan SHA-256.
Future<File> downloadAndVerify(
  ReleaseInfo r,
  Directory dir,
  http.Client client, {
  void Function(int received, int total)? onProgress,
}) async {
  final expected = r.sha256;
  if (expected == null) {
    throw const UpdateVerifyException(
      'Rilis ini tidak mencantumkan SHA-256, jadi tidak dipasang demi keamanan.',
    );
  }
  await dir.create(recursive: true);
  final safeName = r.assetName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  final out = File('${dir.path}/$safeName');
  final req = http.Request('GET', r.assetUrl);
  final res = await client.send(req);
  if (res.statusCode != 200) {
    throw HttpException('Unduhan gagal: server membalas ${res.statusCode}');
  }
  final total = res.contentLength ?? r.size;
  var got = 0;
  final sink = out.openWrite();
  try {
    await for (final chunk in res.stream) {
      sink.add(chunk);
      got += chunk.length;
      onProgress?.call(got, total);
    }
  } finally {
    await sink.close();
  }
  final actual = await sha256OfFile(out);
  if (actual != expected.toLowerCase()) {
    await out.delete();
    throw const UpdateVerifyException('SHA-256 tidak cocok: berkas dibuang, jangan dipasang.');
  }
  return out;
}
