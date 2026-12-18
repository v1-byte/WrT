import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/page_recorder.dart';

Map<String, dynamic> _snap() => {
      'url': 'https://example.com/a/b?token=rahasia#x',
      'title': 'Contoh',
      'ua': 'UA-Test',
      'viewport': {'w': 360, 'h': 700},
      'html': '<!DOCTYPE html>\n<html><head><link rel="stylesheet" href="css/style-0.css"></head><body>Halo</body></html>',
      'styles': [
        {'href': 'https://example.com/app.css?v=9', 'text': 'body{color:red}'},
      ],
      'resources': [
        {'u': 'https://cdn.example.com/x.js?key=1', 'type': 'script', 'ms': 12, 'size': 100},
      ],
      'scripts': ['https://cdn.example.com/x.js?key=1'],
    };

String _msg(String token, Map<String, dynamic> body) =>
    jsonEncode({...body, 't': token});

void main() {
  group('normalizeRequest', () {
    test('URL dibersihkan dan isi JSON di-parse', () {
      final r = normalizeRequest({
        'ts': '2026-12-03T10:00:00Z',
        'm': 'GET',
        'u': 'https://api.example.com/v1/items?token=abc#f',
        's': 200,
        'ct': 'application/json',
        'ms': 42,
        'b': '{"a":1}',
      })!;
      expect(r['url'], 'https://api.example.com/v1/items');
      expect(r['body'], {'a': 1});
      expect(r['status'], 200);
    });

    test('isi JSON tak valid disimpan sebagai teks', () {
      final r = normalizeRequest({'u': 'https://x.test/a', 'b': 'bukan json'})!;
      expect(r['body'], 'bukan json');
    });

    test('isi terlalu besar -> bodyOmitted tanpa body', () {
      final r = normalizeRequest(
          {'u': 'https://x.test/a', 'b': null, 'trunc': true})!;
      expect(r.containsKey('body'), isFalse);
      expect(r['bodyOmitted'], isNotNull);
    });

    test('entri tanpa URL ditolak', () {
      expect(normalizeRequest({'m': 'GET'}), isNull);
      expect(normalizeRequest('x'), isNull);
    });
  });

  group('PageRecorder.onMessage', () {
    test('menolak token salah dan pesan sebelum merekam', () {
      final rec = PageRecorder();
      rec.onMessage(_msg('abc', {'kind': 'req', 'data': {'u': 'https://x.test/'}}));
      expect(rec.requestCount, 0);
      rec.debugBegin('abc');
      rec.onMessage(_msg('salah', {'kind': 'req', 'data': {'u': 'https://x.test/'}}));
      expect(rec.requestCount, 0);
      rec.onMessage('bukan json');
      expect(rec.requestCount, 0);
    });

    test('menerima permintaan bertoken benar', () {
      final rec = PageRecorder()..debugBegin('abc');
      rec.onMessage(_msg('abc', {'kind': 'req', 'data': {'u': 'https://x.test/a?q=1', 'm': 'GET', 's': 200}}));
      expect(rec.requestCount, 1);
    });

    test('dibatasi maxRequests', () {
      final rec = PageRecorder()..debugBegin('abc');
      for (var i = 0; i < PageRecorder.maxRequests + 20; i++) {
        rec.onMessage(_msg('abc', {'kind': 'req', 'data': {'u': 'https://x.test/$i'}}));
      }
      expect(rec.requestCount, PageRecorder.maxRequests);
    });
  });

  group('buildRecordingZip', () {
    test('isi ZIP lengkap dan URL tanpa query', () {
      final bytes = buildRecordingZip(RecordingData(
        snapshot: _snap(),
        requests: [
          normalizeRequest({'u': 'https://api.example.com/v1?token=abc', 'm': 'GET', 's': 200, 'ct': 'application/json', 'b': '{"ok":true}'})!,
        ],
        startedAt: DateTime.utc(2026, 12, 3, 10),
        endedAt: DateTime.utc(2026, 12, 3, 10, 5),
      ));
      final zip = ZipDecoder().decodeBytes(bytes);
      final names = zip.files.map((f) => f.name).toSet();
      expect(names, containsAll([
        'index.html',
        'css/style-0.css',
        'data/page.json',
        'data/requests.json',
        'data/resources.json',
        'README.txt',
      ]));
      String text(String n) =>
          utf8.decode(zip.files.firstWhere((f) => f.name == n).content as List<int>);

      expect(text('index.html'), contains('Halo'));
      expect(text('css/style-0.css'), 'body{color:red}');

      final page = jsonDecode(text('data/page.json')) as Map;
      expect(page['url'], 'https://example.com/a/b');
      expect(page['counts']['requests'], 1);
      expect(page['counts']['jsonBodies'], 1);

      final reqs = jsonDecode(text('data/requests.json')) as List;
      expect(reqs.single['body'], {'ok': true});

      final all = names.map(text).join('\n');
      expect(all, isNot(contains('token=')));
      expect(all, isNot(contains('rahasia')));
      expect(all, isNot(contains('key=1')));
    });

    test('snapshot kosong tidak melempar', () {
      final bytes = buildRecordingZip(RecordingData(
        snapshot: const {},
        requests: const [],
        startedAt: DateTime.utc(2026),
        endedAt: DateTime.utc(2026),
      ));
      expect(bytes, isNotEmpty);
    });
  });

  test('recordingFileName', () {
    expect(
      recordingFileName('https://Sub.Example.com/x', DateTime(2026, 12, 3, 9, 8, 7)),
      'wrt-rec-sub.example.com-20261203-090807.zip',
    );
    expect(recordingFileName('', DateTime(2026, 1, 2, 3, 4, 5)),
        'wrt-rec-halaman-20260102-030405.zip');
  });
}
