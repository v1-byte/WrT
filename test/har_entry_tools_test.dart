import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/har_capture.dart';
import 'package:wrt_flutter/services/har_entry_tools.dart';

Map<String, dynamic> _entry({
  String method = 'GET',
  String url = 'https://api.example.com/x?a=1',
  int status = 200,
  String start = '2026-12-11T05:00:00Z',
  num time = 100,
  num size = 0,
  String? source,
  String? type,
  List<Map<String, String>> reqHeaders = const [],
  Map<String, dynamic>? postData,
  String? bodyText,
}) =>
    {
      'startedDateTime': start,
      'time': time,
      'request': {
        'method': method,
        'url': url,
        'httpVersion': 'HTTP/2.0',
        'headers': reqHeaders,
        'queryString': [
          {'name': 'a', 'value': '1'}
        ],
        if (postData != null) 'postData': postData,
      },
      'response': {
        'status': status,
        'statusText': '',
        'httpVersion': 'HTTP/2.0',
        'headers': [
          {'name': 'content-type', 'value': 'application/json'}
        ],
        'content': {
          'size': size,
          'mimeType': 'application/json',
          if (bodyText != null) 'text': bodyText,
        },
      },
      'timings': {'send': -1, 'wait': 90, 'receive': 10, 'dns': -1},
      if (source != null) '_wrtSource': source,
      if (type != null) '_resourceType': type,
    };

void main() {
  group('shellQuote', () {
    test('membungkus dengan kutip tunggal dan meloloskan kutip di dalamnya', () {
      expect(shellQuote('abc'), "'abc'");
      expect(shellQuote("it's"), r"'it'\''s'");
    });
  });

  group('harCurl', () {
    test('GET: URL dan header tersimpan, tanpa -X', () {
      final e = _entry(reqHeaders: [
        {'name': 'accept', 'value': 'application/json'}
      ]);
      expect(harCurl(e), "curl 'https://api.example.com/x?a=1' -H 'accept: application/json'");
    });

    test('POST dengan isi teks memakai -X dan --data-raw', () {
      final e = _entry(
        method: 'POST',
        reqHeaders: [
          {'name': 'content-type', 'value': 'application/json'}
        ],
        postData: {'mimeType': 'application/json', 'text': '{"a":1}'},
      );
      expect(
        harCurl(e),
        "curl 'https://api.example.com/x?a=1' -X POST -H 'content-type: application/json' --data-raw '{\"a\":1}'",
      );
    });

    test('form: tiap parameter menjadi --data-urlencode, berkas dilewati', () {
      final e = _entry(method: 'POST', postData: {
        'mimeType': 'multipart/form-data',
        'params': [
          {'name': 'q', 'value': 'halo dunia'},
          {'name': 'f', 'fileName': 'a.png', 'contentType': 'image/png'},
        ],
      });
      final c = harCurl(e);
      expect(c, contains("--data-urlencode 'q=halo dunia'"));
      expect(c, isNot(contains('a.png')));
    });

    test('tanpa URL menghasilkan teks kosong', () {
      expect(harCurl({'request': {'method': 'GET', 'url': ''}}), '');
      expect(harCurl({}), '');
    });

    test('dari rekaman nyata: header dan isi JSON ikut', () async {
      final rec = HarCaptureRecorder();
      String? script;
      await rec.start((js) async => script = js);
      final token = RegExp(r"\)\('([a-f0-9]+)'\)").firstMatch(script!)!.group(1)!;
      rec.onMessage(jsonEncode({
        't': token,
        'kind': 'entry',
        'data': {
          'ts': '2026-12-11T05:00:00Z',
          'u': 'https://api.example.com/x',
          'm': 'POST',
          's': 200,
          'ct': 'application/json',
          'qh': [
            {'name': 'Content-Type', 'value': 'application/json'}
          ],
          'qb': '{"a":1}',
        },
      }));
      final entries = rec.stop().entries;
      expect(entries, hasLength(1));
      expect(
        harCurl(entries.first),
        "curl 'https://api.example.com/x' -X POST -H 'content-type: application/json' --data-raw '{\"a\":1}'",
      );
      rec.dispose();
    });
  });

  group('harResponseText', () {
    test('mengembalikan teks bila ada, null bila tidak', () {
      expect(harResponseText(_entry(bodyText: '{"ok":true}')), '{"ok":true}');
      expect(harResponseText(_entry()), isNull);
      expect(harResponseText({}), isNull);
    });
  });

  group('isFailedHarEntry', () {
    test('fetch/XHR tanpa status gagal; resource tanpa status dan ping tidak', () {
      expect(isFailedHarEntry(_entry(status: 0)), isTrue);
      expect(isFailedHarEntry(_entry(status: 404)), isFalse);
      expect(isFailedHarEntry(_entry(status: 0, source: 'resourceTiming')), isFalse);
      expect(isFailedHarEntry(_entry(status: 0, source: 'onLoadResource')), isFalse);
      expect(isFailedHarEntry(_entry(status: 0, type: 'ping')), isFalse);
    });
  });

  group('summarizeHar', () {
    test('jumlah, ukuran, gagal, dan rentang waktu', () {
      final sum = summarizeHar([
        _entry(size: 1000),
        _entry(start: '2026-12-11T05:00:00.500Z', time: 200, size: 500, status: 0),
        _entry(size: -1, source: 'resourceTiming', status: 0),
      ]);
      expect(sum.count, 3);
      expect(sum.bytes, 1500);
      expect(sum.failed, 1);
      expect(sum.spanMs, closeTo(700, 0.001));
    });

    test('daftar kosong aman', () {
      final sum = summarizeHar(const []);
      expect(sum.count, 0);
      expect(sum.bytes, 0);
      expect(sum.spanMs, 0);
      expect(sum.failed, 0);
    });
  });

  group('harDetailSections', () {
    test('memuat bagian yang ada saja, berurutan', () {
      final titles = harDetailSections(_entry(
        reqHeaders: [
          {'name': 'accept', 'value': '*/*'}
        ],
        bodyText: '{"ok":true}',
      )).map((s) => s.title).toList();
      expect(titles, ['Ringkasan', 'Waktu', 'Parameter query', 'Header permintaan', 'Header respons', 'Isi respons']);
    });

    test('waktu -1 (tidak tersedia) tidak ditampilkan', () {
      final waktu = harDetailSections(_entry()).firstWhere((s) => s.title == 'Waktu').body;
      expect(waktu, contains('wait: 90 ms'));
      expect(waktu, isNot(contains('dns')));
      expect(waktu, isNot(contains('send')));
    });

    test('isi respons panjang dipotong untuk tampilan', () {
      final long = 'x' * 500;
      final sec = harDetailSections(_entry(bodyText: long), maxBody: 100).firstWhere((s) => s.title == 'Isi respons');
      expect(sec.body, contains('dipotong untuk tampilan'));
      expect(sec.body.length, lessThan(200));
    });

    test('status 0 tampil sebagai tidak diketahui', () {
      final ringkas = harDetailSections(_entry(status: 0)).first.body;
      expect(ringkas, contains('Status: tidak diketahui'));
    });
  });
}
