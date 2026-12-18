import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';

/// Satu permintaan fetch/XHR dari ZIP rekam halaman (data/requests.json).
class ZipRequestRow {
  const ZipRequestRow({
    required this.method,
    required this.url,
    required this.status,
    required this.type,
    required this.durationMs,
  });
  final String method;
  final String url;
  final int status; // 0 = gagal / tanpa status
  final String type; // kategori dari Content-Type
  final int durationMs;
  String get host => Uri.tryParse(url)?.host ?? '';
}

/// Satu resource halaman (data/resources.json).
class ZipResourceRow {
  const ZipResourceRow({
    required this.url,
    required this.type,
    required this.durationMs,
    required this.bytes,
  });
  final String url;
  final String type;
  final int durationMs;
  final int bytes; // -1 bila tidak diketahui
  String get host => Uri.tryParse(url)?.host ?? '';
}

class RecordingZipView {
  const RecordingZipView({
    required this.pageUrl,
    required this.title,
    required this.requests,
    required this.resources,
    this.error,
  });
  final String pageUrl;
  final String title;
  final List<ZipRequestRow> requests;
  final List<ZipResourceRow> resources;
  final String? error;
}

/// Kategori tipe dari Content-Type atau tipe resource. Hasilnya selalu pendek.
String typeCategory(String? raw) {
  final t = (raw ?? '').toLowerCase();
  if (t.isEmpty) return 'lainnya';
  if (t.contains('json')) return 'json';
  if (t.contains('html')) return 'html';
  if (t.contains('javascript') || t.contains('ecmascript') || t == 'script') return 'script';
  if (t.contains('css') || t == 'stylesheet') return 'css';
  if (t.startsWith('image') || t == 'img') return 'gambar';
  if (t.startsWith('font') || t.contains('woff') || t == 'font') return 'font';
  if (t.contains('xml')) return 'xml';
  if (t.startsWith('text') || t == 'text') return 'teks';
  if (t == 'fetch' || t == 'xhr') return t;
  return 'lainnya';
}

int _int(Object? v, [int fallback = -1]) => v is num ? v.toInt() : fallback;

/// Membaca ZIP rekam halaman. Isi yang rusak menghasilkan [RecordingZipView.error],
/// tidak melempar, supaya layar tetap bisa menjelaskan masalahnya.
RecordingZipView readRecordingZip(Uint8List bytes) {
  try {
    final archive = ZipDecoder().decodeBytes(bytes);
    Object? json(String name) {
      final f = archive.findFile(name);
      if (f == null) return null;
      return jsonDecode(utf8.decode(f.content as List<int>, allowMalformed: true));
    }

    final page = json('data/page.json');
    final pageMap = page is Map ? page : const {};
    final reqs = <ZipRequestRow>[];
    final rawReqs = json('data/requests.json');
    if (rawReqs is List) {
      for (final r in rawReqs) {
        if (r is! Map) continue;
        reqs.add(ZipRequestRow(
          method: '${r['method'] ?? 'GET'}',
          url: '${r['url'] ?? ''}',
          status: _int(r['status'], 0),
          type: typeCategory(r['contentType']?.toString()),
          durationMs: _int(r['durationMs'], 0),
        ));
      }
    }
    final res = <ZipResourceRow>[];
    final rawRes = json('data/resources.json');
    if (rawRes is Map && rawRes['resources'] is List) {
      for (final r in rawRes['resources'] as List) {
        if (r is! Map) continue;
        res.add(ZipResourceRow(
          url: '${r['url'] ?? ''}',
          type: typeCategory('${r['type'] ?? ''}'),
          durationMs: _int(r['durationMs'], 0),
          bytes: _int(r['transferBytes']),
        ));
      }
    }
    return RecordingZipView(
      pageUrl: '${pageMap['url'] ?? ''}',
      title: '${pageMap['title'] ?? ''}',
      requests: reqs,
      resources: res,
    );
  } catch (e) {
    return RecordingZipView(
      pageUrl: '',
      title: '',
      requests: const [],
      resources: const [],
      error: 'ZIP tidak bisa dibaca: $e',
    );
  }
}
