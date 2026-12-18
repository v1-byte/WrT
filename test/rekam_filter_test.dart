import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/har_capture.dart';
import 'package:wrt_flutter/services/zip_preview.dart';

Map<String, dynamic> _e(String pageref, String url, int status, {String type = 'fetch'}) => {
      'pageref': pageref,
      'request': {'method': 'GET', 'url': url},
      'response': {'status': status, 'content': {'mimeType': 'text/plain'}},
      '_resourceType': type,
    };

void main() {
  final cap = HarCaptureData(
    startedAt: DateTime(2026),
    endedAt: DateTime(2026),
    pages: [
      {'id': 'p1', '_url': 'https://a.test/'},
      {'id': 'p2', '_url': 'https://b.test/'},
    ],
    entries: [
      _e('p1', 'https://a.test/x', 200),
      _e('p1', 'https://a.test/y', 404, type: 'image'),
      _e('p2', 'https://b.test/z', 500),
      _e('p2', 'https://b.test/w', 0),
    ],
  );

  test('keepWhere menyaring status dan membuang page yang tidak dirujuk', () {
    final ok = cap.keepWhere((e) => (e['response'] as Map)['status'] == 200);
    expect(ok.entries.length, 1);
    expect(ok.pages.map((p) => p['id']), ['p1']);
  });

  test('keepWhere tanpa kecocokan menyisakan satu page (tidak kosong total)', () {
    final none = cap.keepWhere((_) => false);
    expect(none.entries, isEmpty);
    expect(none.pages.length, 1);
  });

  test('readRecordingZip membaca requests dan resources', () {
    final archive = Archive()
      ..addFile(ArchiveFile('data/page.json', 0,
          utf8.encode(jsonEncode({'url': 'https://a.test/', 'title': 'Judul'}))))
      ..addFile(ArchiveFile('data/requests.json', 0, utf8.encode(jsonEncode([
        {'method': 'GET', 'url': 'https://a.test/api', 'status': 404, 'contentType': 'application/json', 'durationMs': 12},
        {'method': 'POST', 'url': 'https://b.test/x', 'status': 0, 'contentType': null, 'durationMs': 3},
      ]))))
      ..addFile(ArchiveFile('data/resources.json', 0, utf8.encode(jsonEncode({
        'resources': [
          {'url': 'https://a.test/i.png', 'type': 'image', 'durationMs': 5, 'transferBytes': 2048},
        ],
        'scripts': [],
      }))));
    final bytes = Uint8List.fromList(ZipEncoder().encode(archive)!);
    final v = readRecordingZip(bytes);
    expect(v.error, isNull);
    expect(v.title, 'Judul');
    expect(v.requests.length, 2);
    expect(v.requests[0].status, 404);
    expect(v.requests[0].type, 'json');
    expect(v.requests[1].status, 0);
    expect(v.requests[1].type, 'lainnya');
    expect(v.resources.single.bytes, 2048);
    expect(v.resources.single.host, 'a.test');
  });

  test('ZIP rusak menghasilkan pesan galat, tidak melempar', () {
    final v = readRecordingZip(Uint8List.fromList([1, 2, 3]));
    expect(v.error, isNotNull);
    expect(v.requests, isEmpty);
  });

  test('kategori tipe', () {
    expect(typeCategory('text/html; charset=utf-8'), 'html');
    expect(typeCategory('image/png'), 'gambar');
    expect(typeCategory('application/javascript'), 'script');
    expect(typeCategory(null), 'lainnya');
  });
}
