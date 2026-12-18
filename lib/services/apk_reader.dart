import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

/// Pembaca APK, hanya-baca: izin, komponen, sertifikat (v2/v3), URL di dex.
const _maxApk = 200 * 1024 * 1024;
const _maxAxmlBytes = 16 * 1024 * 1024;

int _u16(Uint8List b, int o) => b[o] | b[o + 1] << 8;
int _u32(Uint8List b, int o) => _u16(b, o) | _u16(b, o + 2) << 16;

/// (nama elemen, atribut) dari AndroidManifest.xml biner.
List<(String, Map<String, String>)> parseAxml(Uint8List b) {
  // Refuse implausibly large or undersized inputs before examining chunk
  // offsets. Additional per-chunk checks below bound work and prevent OOB reads.
  if (b.length < 8 || b.length > _maxAxmlBytes) return const [];
  final strings = <String>[];
  var resIds = <int>[];
  final out = <(String, Map<String, String>)>[];
  var o = 8;
  while (o + 8 <= b.length) {
    final type = _u16(b, o), size = _u32(b, o + 4);
    if (size < 8 || o + size > b.length) break;
    if (type == 0x0001) {
      if (size < 28) break;
      final count = _u32(b, o + 8), utf = _u32(b, o + 16) & 0x100 != 0;
      if (count > 65536 || o + 28 + count * 4 > o + size) break;
      final start = o + _u32(b, o + 20);
      for (var i = 0; i < count; i++) {
        var p = start + _u32(b, o + 28 + i * 4);
        if (p < o || p >= o + size) break;
        if (utf) {
          if (p + 2 > o + size) break;
          p += b[p] & 0x80 != 0 ? 2 : 1;
          if (p >= o + size) break;
          var n = b[p++];
          if (n & 0x80 != 0) {
            if (p >= o + size) break;
            n = (n & 0x7f) << 8 | b[p++];
          }
          if (p + n > o + size) break;
          strings.add(utf8.decode(b.sublist(p, p + n), allowMalformed: true));
        } else {
          if (p + 2 > o + size) break;
          var n = _u16(b, p);
          p += 2;
          if (n & 0x8000 != 0) {
            if (p + 2 > o + size) break;
            n = (n & 0x7fff) << 16 | _u16(b, p);
            p += 2;
          }
          if (p + n * 2 > o + size) break;
          strings.add(String.fromCharCodes([for (var k = 0; k < n; k++) _u16(b, p + k * 2)]));
        }
      }
    } else if (type == 0x0180) {
      if ((size - 8) % 4 != 0) break;
      resIds = [for (var p = o + 8; p + 4 <= o + size; p += 4) _u32(b, p)];
    } else if (type == 0x0102) {
      if (size < 36) break;
      String s(int i) => i >= 0 && i < strings.length ? strings[i] : '';
      final attrs = <String, String>{};
      final attrSize = _u16(b, o + 26), attrCount = _u16(b, o + 28);
      var p = o + 16 + _u16(b, o + 24);
      if (attrSize < 20 || attrCount > 4096 || p + attrSize * attrCount > o + size) break;
      for (var i = 0; i < attrCount; i++, p += attrSize) {
        final ni = _u32(b, p + 4), kind = b[p + 15], data = _u32(b, p + 16);
        var name = s(ni);
        if (name.isEmpty && ni < resIds.length && resIds[ni] == 0x01010003) name = 'name';
        attrs[name] = kind == 0x03
            ? s(data)
            : kind == 0x12
                ? '${data != 0}'
                : '$data';
      }
      out.add((s(_u32(b, o + 20)), attrs));
    }
    o += size;
  }
  return out;
}

/// URL di tabel string dex.
Set<String> dexUrls(Uint8List b) {
  final out = <String>{};
  if (b.length < 0x70) return out;
  final count = _u32(b, 0x38), table = _u32(b, 0x3c);
  for (var i = 0; i < count && table + i * 4 + 4 <= b.length && out.length < 200; i++) {
    var p = _u32(b, table + i * 4);
    while (p < b.length && b[p] & 0x80 != 0) {
      p++;
    }
    p++;
    var end = p;
    while (end < b.length && b[end] != 0) {
      end++;
    }
    if (end - p < 8 || end - p > 300 || b[p] != 0x68) continue;
    final s = utf8.decode(b.sublist(p, end), allowMalformed: true);
    if (s.startsWith('http://') || s.startsWith('https://')) out.add(s.split('?').first);
  }
  return out;
}

/// SHA-256 sertifikat penanda tangan dari APK Signing Block, atau null.
String? signerSha256(Uint8List b) {
  for (var e = b.length - 22; e >= 0 && e > b.length - 65558; e--) {
    if (_u32(b, e) != 0x06054b50) continue;
    final cd = _u32(b, e + 16);
    if (cd < 32 || cd > b.length || latin1.decode(b.sublist(cd - 16, cd)) != 'APK Sig Block 42') return null;
    var p = cd - _u32(b, cd - 24);
    while (p + 12 <= cd - 24) {
      final len = _u32(b, p), id = _u32(b, p + 8);
      if (id == 0x7109871a || id == 0xf05368c0) {
        final signedData = p + 12 + 8;
        final digests = signedData + 4;
        final certs = digests + 4 + _u32(b, digests);
        final n = _u32(b, certs + 4);
        return sha256.convert(b.sublist(certs + 8, certs + 8 + n)).toString();
      }
      p += 8 + len;
    }
    return null;
  }
  return null;
}

/// Tingkat izin: 2 = merah (data pribadi/perangkat sensitif), 1 = kuning, 0 = biasa.
const _permMerah = {
  'READ_SMS', 'RECEIVE_SMS', 'SEND_SMS', 'READ_CALL_LOG', 'WRITE_CALL_LOG',
  'PROCESS_OUTGOING_CALLS', 'CALL_PHONE', 'ANSWER_PHONE_CALLS', 'READ_PHONE_STATE',
  'READ_PHONE_NUMBERS', 'READ_CONTACTS', 'WRITE_CONTACTS', 'GET_ACCOUNTS',
  'ACCESS_FINE_LOCATION', 'ACCESS_BACKGROUND_LOCATION', 'CAMERA', 'RECORD_AUDIO',
  'BODY_SENSORS', 'READ_EXTERNAL_STORAGE', 'WRITE_EXTERNAL_STORAGE',
  'MANAGE_EXTERNAL_STORAGE', 'REQUEST_INSTALL_PACKAGES', 'SYSTEM_ALERT_WINDOW',
  'BIND_ACCESSIBILITY_SERVICE', 'BIND_DEVICE_ADMIN', 'BIND_VPN_SERVICE',
  'QUERY_ALL_PACKAGES',
};
const _permKuning = {
  'ACCESS_COARSE_LOCATION', 'READ_MEDIA_IMAGES', 'READ_MEDIA_VIDEO', 'READ_MEDIA_AUDIO',
  'POST_NOTIFICATIONS', 'BLUETOOTH_CONNECT', 'BLUETOOTH_SCAN', 'NEARBY_WIFI_DEVICES',
  'CHANGE_WIFI_STATE', 'NFC', 'WAKE_LOCK', 'RECEIVE_BOOT_COMPLETED', 'FOREGROUND_SERVICE',
};

/// Izin bisa datang sebagai "android.permission.CAMERA"; yang dicek nama pendeknya.
int permLevel(String perm) {
  final short = perm.split('.').last;
  if (_permMerah.contains(short)) return 2;
  if (_permKuning.contains(short)) return 1;
  return 0;
}

const _levelTag = ['biasa', 'KUNING', 'MERAH'];

/// Baca base.apk beserta split APK-nya (config dan fitur). Hasil:
/// 'text' untuk disalin/disimpan, 'perms' untuk diberi warna di layar.
/// Semua nilai bertipe sederhana supaya aman dikirim lewat compute().
Map<String, dynamic> readApkData(List<String> paths) {
  final out = StringBuffer();
  final perms = <String, int>{};
  final exported = <String>{};
  final urls = <String>{};
  final flags = <String>[];
  var total = 0;
  var read = 0;
  String? cert;

  for (var i = 0; i < paths.length; i++) {
    final path = paths[i];
    final name = path.split('/').last;
    final file = File(path);
    if (!file.existsSync()) {
      out.writeln('($name tidak ditemukan, dilewati)');
      continue;
    }
    if (file.lengthSync() > _maxApk) {
      out.writeln('($name lebih dari 200 MB, dilewati)');
      continue;
    }
    final bytes = file.readAsBytesSync();
    total += bytes.length;
    read++;
    if (i == 0) {
      try {
        cert = signerSha256(bytes);
      } catch (_) {
        cert = null;
      }
    }
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      out.writeln('($name bukan APK yang bisa dibaca)');
      continue;
    }
    try {
      final manifest = zip.findFile('AndroidManifest.xml');
      if (manifest == null) continue;
      final m = parseAxml(manifest.content as Uint8List);
      for (final (t, a) in m) {
        if (t == 'uses-permission') {
          final p = a['name'] ?? '?';
          perms[p] = permLevel(p);
        }
        if (t == 'application' && i == 0) {
          flags
            ..add('debuggable=${a['debuggable'] ?? 'false'}')
            ..add('allowBackup=${a['allowBackup'] ?? 'bawaan'}')
            ..add('cleartext=${a['usesCleartextTraffic'] ?? 'bawaan'}');
        }
        if (a['exported'] == 'true') exported.add('$t: ${a['name']}');
      }
    } catch (_) {
      out.writeln('(manifest $name tidak bisa dibaca)');
    }
    try {
      for (final f in zip.files) {
        if (RegExp(r'^classes\d*\.dex$').hasMatch(f.name) && urls.length < 200) {
          urls.addAll(dexUrls(f.content as Uint8List));
        }
      }
    } catch (_) {
      out.writeln('(dex $name tidak bisa dibaca)');
    }
  }

  final sorted = perms.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final merah = sorted.where((e) => e.value == 2).length;
  final kuning = sorted.where((e) => e.value == 1).length;

  final head = StringBuffer()
    ..writeln('Paket: $read APK dibaca (base + split)')
    ..writeln('Ukuran total: ${(total / 1048576).toStringAsFixed(1)} MB')
    ..writeln('Sertifikat SHA-256: ${cert ?? 'tidak ada blok v2/v3'}');
  out.write(head.toString());
  out.writeln('\nIzin (${sorted.length}): $merah merah, $kuning kuning');
  for (final e in sorted) {
    out.writeln('[${_levelTag[e.value]}] ${e.key}');
  }
  out.writeln('\nFlag aplikasi: ${flags.isEmpty ? '-' : flags.join(' ')}');
  if (exported.isNotEmpty) {
    out.writeln('\nKomponen exported (${exported.length}):');
    exported.forEach(out.writeln);
  }
  out.writeln('\nURL di dex (${urls.length}):\n${urls.take(100).join('\n')}');

  return {
    'text': out.toString(),
    'perms': [for (final e in sorted) {'name': e.key, 'level': e.value}],
  };
}
