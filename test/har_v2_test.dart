import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/har_capture.dart';

Future<({HarCaptureRecorder rec, String token})> _begin() async {
  final rec = HarCaptureRecorder();
  String? script;
  await rec.start((js) async => script = js);
  final token = RegExp(r"\)\('([a-f0-9]+)'\)").firstMatch(script!)!.group(1)!;
  return (rec: rec, token: token);
}

void _send(HarCaptureRecorder rec, String token, Map<String, dynamic> data) => rec.onMessage(
    jsonEncode({'t': token, 'kind': 'entry', 'data': {'ts': '2026-12-11T05:00:00Z', 'm': 'GET', 's': 200, ...data}}));

void _res(HarCaptureRecorder rec, String token, Map<String, dynamic> data) => rec.onMessage(jsonEncode({
      't': token,
      'kind': 'res',
      'data': {'ts': DateTime.now().toUtc().toIso8601String(), 'm': 'GET', 'ti': 'img', ...data},
    }));

Map<String, dynamic> _sub(Map<String, dynamic> m, String k) => m[k] as Map<String, dynamic>;

void main() {
  group('nama berkas HAR', () {
    test('wrt_har_<domain halaman utama>_<waktu>.har, huruf kecil tanpa karakter khusus', () async {
      final b = await _begin();
      b.rec.navigated('https://Sub.Example.co.id/path?x=1');
      _send(b.rec, b.token, {'u': 'https://api.example.co.id/x'});
      final name = b.rec.stop().suggestedFileName;
      expect(name, matches(RegExp(r'^wrt_har_sub\.example\.co\.id_\d{8}-\d{6}\.har$')));
      b.rec.dispose();
    });

    test('tanpa halaman: wrt_har_<waktu>.har', () async {
      final b = await _begin();
      final name = b.rec.stop().suggestedFileName;
      expect(name, matches(RegExp(r'^wrt_har_\d{8}-\d{6}\.har$')));
      b.rec.dispose();
    });
  });

  group('isi teks', () {
    test('isTextType menerima JSON, XML, JS, CSS, form, dan teks; menolak HTML, SSE, dan biner', () {
      for (final t in [
        'application/json',
        'application/problem+json',
        'application/xml',
        'text/xml',
        'application/javascript',
        'text/css',
        'application/x-www-form-urlencoded',
        'text/plain; charset=utf-8',
        'text/csv',
      ]) {
        expect(HarCaptureRecorder.isTextType(t), isTrue, reason: t);
      }
      for (final t in ['text/html; charset=utf-8', 'text/event-stream', 'image/png', 'application/octet-stream', '']) {
        expect(HarCaptureRecorder.isTextType(t), isFalse, reason: t);
      }
    });

    test('respons text/plain dan JS disimpan sebagai teks; HTML tetap dilewati', () async {
      final b = await _begin();
      _send(b.rec, b.token, {'u': 'https://x.test/a', 'ct': 'text/plain; charset=utf-8', 'rb': 'hasil: ok', 'rl': 10});
      _send(b.rec, b.token, {'u': 'https://x.test/b', 'ct': 'application/javascript', 'rb': 'var a=1;'});
      _send(b.rec, b.token, {'u': 'https://x.test/c', 'ct': 'text/html', 'rb': '<p>x</p>', 'rl': 8});
      final e = b.rec.stop().entries;
      expect(_sub(_sub(e[0], 'response'), 'content')['text'], 'hasil: ok');
      expect(_sub(_sub(e[1], 'response'), 'content')['text'], 'var a=1;');
      final html = _sub(_sub(e[2], 'response'), 'content');
      expect(html.containsKey('text'), isFalse);
      expect(html['comment'], contains('bukan JSON'));
      b.rec.dispose();
    });

    test('teks biasa yang disamarkan: token JWT tidak ikut tersimpan', () async {
      final b = await _begin();
      const jwt = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U';
      _send(b.rec, b.token, {'u': 'https://x.test/t', 'ct': 'text/plain', 'rb': 'session=$jwt'});
      final text = _sub(_sub(b.rec.stop().entries.single, 'response'), 'content')['text'] as String;
      expect(text, isNot(contains(jwt)));
      b.rec.dispose();
    });

    test('permintaan teks dengan Content-Type jelas disimpan; tanpa Content-Type tetap dilewati', () async {
      final b = await _begin();
      _send(b.rec, b.token, {
        'u': 'https://x.test/p1',
        'm': 'POST',
        'qb': 'a plain body',
        'qh': [
          {'name': 'Content-Type', 'value': 'text/plain'}
        ],
      });
      _send(b.rec, b.token, {'u': 'https://x.test/p2', 'm': 'POST', 'qb': 'hello world'});
      final e = b.rec.stop().entries;
      final p1 = _sub(_sub(e[0], 'request'), 'postData');
      expect(p1['text'], 'a plain body');
      expect(p1['mimeType'], 'text/plain');
      final p2 = _sub(_sub(e[1], 'request'), 'postData');
      expect(p2.containsKey('text'), isFalse);
      expect(p2['comment'], contains('bukan JSON'));
      b.rec.dispose();
    });

    test('rc=timeout dicatat dengan keterangan batas waktu dan tanpa isi', () async {
      final b = await _begin();
      _send(b.rec, b.token, {'u': 'https://x.test/stream', 'ct': 'application/json', 'rc': 'timeout'});
      final c = _sub(_sub(b.rec.stop().entries.single, 'response'), 'content');
      expect(c['comment'], contains('10 detik'));
      expect(c.containsKey('text'), isFalse);
      b.rec.dispose();
    });
  });

  group('Resource Timing (pesan kind res)', () {
    test('entri res menjadi resourceTiming dengan ukuran, versi HTTP, waktu, dan URL disamarkan', () async {
      final b = await _begin();
      _res(b.rec, b.token, {
        'u': 'https://cdn.test/a.png?token=zz&w=2',
        'ms': 12.5,
        's': 200,
        'xs': 0,
        'rl': 300,
        'dl': 600,
        'hv': 'h2',
        'tm': {'blocked': 1, 'dns': -1, 'connect': -1, 'ssl': -1, 'wait': 4, 'receive': 3},
      });
      final e = b.rec.stop().entries.single;
      expect(e['_wrtSource'], 'resourceTiming');
      expect(e['_resourceType'], 'image');
      expect(_sub(e, 'request')['url'], 'https://cdn.test/a.png?token=%5Bredacted%5D&w=2');
      expect(_sub(e, 'request')['httpVersion'], 'HTTP/2.0');
      expect(_sub(e, 'response')['status'], 200);
      expect(_sub(_sub(e, 'response'), 'content')['size'], 600);
      expect(_sub(e, 'response')['bodySize'], 300);
      expect(e['_transferSize'], 0);
      expect(_sub(e, 'timings')['wait'], 4);
      expect(e['time'], 12.5);
      b.rec.dispose();
    });

    test('status 0 bila WebView tidak melaporkan status; comment menjelaskan keterbatasannya', () async {
      final b = await _begin();
      _res(b.rec, b.token, {'u': 'https://cdn.test/s.css', 'ti': 'css', 'ms': 3});
      final e = b.rec.stop().entries.single;
      expect(_sub(e, 'response')['status'], 0);
      expect(_sub(_sub(e, 'response'), 'content')['comment'], contains('tidak tersedia'));
      expect(_sub(e, 'response')['bodySize'], -1);
      b.rec.dispose();
    });

    test('placeholder onLoadResource diganti resourceTiming, dan onLoadResource yang menyusul tidak menggandakan', () async {
      final b = await _begin();
      // onLoadResource lebih dulu, Resource Timing menyusul.
      b.rec.addResource(url: 'https://cdn.test/s.css', initiatorType: 'css', durationMs: 4);
      expect(b.rec.entryCount, 1);
      _res(b.rec, b.token, {'u': 'https://cdn.test/s.css', 'ti': 'css', 'ms': 4, 's': 200, 'rl': 70, 'dl': 90});
      expect(b.rec.entryCount, 1);
      // Resource Timing lebih dulu, onLoadResource menyusul.
      _res(b.rec, b.token, {'u': 'https://cdn.test/b.png', 'ms': 5, 's': 200});
      expect(b.rec.entryCount, 2);
      b.rec.addResource(url: 'https://cdn.test/b.png', initiatorType: 'img', durationMs: 5);
      expect(b.rec.entryCount, 2);
      final list = b.rec.stop().entries;
      expect(list, hasLength(2));
      expect(list.every((x) => x['_wrtSource'] == 'resourceTiming'), isTrue);
      expect(_sub(_sub(list[0], 'response'), 'content')['size'], 90);
      b.rec.dispose();
    });

    test('kind res diabaikan saat tidak merekam dan saat jeda', () async {
      final idle = HarCaptureRecorder();
      idle.onMessage(jsonEncode({'t': 'x', 'kind': 'res', 'data': {'u': 'https://a.test/i.png'}}));
      expect(idle.entryCount, 0);
      idle.dispose();

      final b = await _begin();
      b.rec.pause();
      _res(b.rec, b.token, {'u': 'https://a.test/i.png'});
      expect(b.rec.entryCount, 0);
      expect(b.rec.ignoredWhilePaused, 1);
      b.rec.resume();
      b.rec.dispose();
    });
  });
}
