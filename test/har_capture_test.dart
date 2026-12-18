import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/har_capture.dart';

void main() {
  test('menghasilkan HAR 1.2 dan menyamarkan rahasia pada URL dan JSON', () async {
    final recorder = HarCaptureRecorder();
    String? script;
    await recorder.start((js) async => script = js);
    final token = RegExp(r"\)\('([a-f0-9]+)'\)").firstMatch(script!)!.group(1)!;
    recorder.onMessage(jsonEncode({
      't': token,
      'kind': 'entry',
      'data': {
        'ts': '2026-12-11T05:00:00Z',
        'u': 'https://api.example.test/v1?q=abc&access_token=hide#fragment',
        'm': 'POST',
        's': 201,
        'ct': 'application/json; charset=utf-8',
        'ms': 27,
        'qh': [
          {'name': 'content-type', 'value': 'application/json'},
          {'name': 'authorization', 'value': 'Bearer hide'},
        ],
        'rh': [
          {'name': 'content-type', 'value': 'application/json'},
          {'name': 'set-cookie', 'value': 'hide'},
        ],
        'qb': '{"name":"Ada","api_key":"secret"}',
        'rb': '{"ok":true,"session":"hidden"}',
      },
    }));
    final capture = recorder.stop();
    final har = jsonDecode(HarCaptureRecorder.toHarJson(capture)) as Map<String, dynamic>;
    final log = har['log'] as Map<String, dynamic>;
    expect(log['version'], '1.2');
    expect(log['entries'], hasLength(1));
    final entry = (log['entries'] as List).single as Map<String, dynamic>;
    final request = entry['request'] as Map<String, dynamic>;
    final response = entry['response'] as Map<String, dynamic>;
    expect(request['url'], 'https://api.example.test/v1?q=abc&access_token=%5Bredacted%5D');
    expect((request['headers'] as List).map((h) => h['name']), ['content-type']);
    expect((response['headers'] as List).map((h) => h['name']), ['content-type']);
    expect(request['postData']['text'], '{"name":"Ada","api_key":"[redacted]"}');
    expect(response['content']['text'], '{"ok":true,"session":"[redacted]"}');
    expect(recorder.recording, isFalse);
    recorder.dispose();
  });

  test('menolak pesan bertoken salah, URL tidak aman dan body JSON terlalu besar', () async {
    final recorder = HarCaptureRecorder();
    String? script;
    await recorder.start((js) async => script = js);
    final token = RegExp(r"\)\('([a-f0-9]+)'\)").firstMatch(script!)!.group(1)!;
    recorder.onMessage(jsonEncode({'t': 'wrong', 'kind': 'entry', 'data': {'u': 'https://x.test'}}));
    recorder.onMessage(jsonEncode({'t': token, 'kind': 'entry', 'data': {'u': 'file:///private'}}));
    recorder.onMessage(jsonEncode({
      't': token,
      'kind': 'entry',
      'data': {'u': 'https://x.test', 'qb': jsonEncode({'payload': List.filled(70000, 'x').join()})},
    }));
    expect(recorder.entryCount, 1);
    final capture = recorder.stop();
    final req = (capture.entries.single['request'] as Map<String, dynamic>);
    // Body terlalu besar tidak disimpan, tetapi diberi keterangan (bukan hilang diam-diam).
    final post = req['postData'] as Map<String, dynamic>;
    expect(post['text'], '');
    expect(post['comment'], contains('dipotong'));
    recorder.dispose();
  });

  test('membatasi jumlah entri dan mengabaikan pesan setelah dimatikan', () async {
    final recorder = HarCaptureRecorder();
    String? script;
    await recorder.start((js) async => script = js);
    final token = RegExp(r"\)\('([a-f0-9]+)'\)").firstMatch(script!)!.group(1)!;
    final largeBody = jsonEncode({'payload': List.filled(9000, 'x').join()});
    for (var i = 0; i < HarCaptureRecorder.maxEntries + 10; i++) {
      recorder.onMessage(jsonEncode({
        't': token,
        'kind': 'entry',
        'data': {'u': 'https://x.test/$i', 's': 200, 'qb': largeBody},
      }));
    }
    expect(recorder.entryCount, HarCaptureRecorder.maxEntries);
    final capture = recorder.stop();
    recorder.onMessage(jsonEncode({'t': token, 'kind': 'entry', 'data': {'u': 'https://late.test'}}));
    expect(capture.entries, hasLength(HarCaptureRecorder.maxEntries));
    final storedBodyBytes = capture.entries.fold<int>(0, (total, entry) {
      final postData = (entry['request'] as Map<String, dynamic>)['postData'];
      return total + (postData is Map ? utf8.encode(postData['text'] as String).length : 0);
    });
    expect(storedBodyBytes, lessThanOrEqualTo(HarCaptureRecorder.maxBodyBytes));
    expect(recorder.entryCount, 0);
    recorder.dispose();
  });

  test('stop menahan salinan sampai markSaved; start dan discard membuangnya', () async {
    final recorder = HarCaptureRecorder();
    String? script;
    await recorder.start((js) async => script = js);
    final token = RegExp(r"\)\('([a-f0-9]+)'\)").firstMatch(script!)!.group(1)!;
    recorder.onMessage(jsonEncode({
      't': token,
      'kind': 'entry',
      'data': {'u': 'https://x.test/a', 's': 200},
    }));
    final capture = recorder.stop();
    expect(recorder.entryCount, 0);
    expect(recorder.unsavedCapture, same(capture));
    expect(recorder.unsavedCapture!.entries, hasLength(1));

    // Penyimpanan berhasil -> salinan boleh dilepas.
    recorder.markSaved();
    expect(recorder.unsavedCapture, isNull);

    // Penyimpanan gagal -> tetap ada; memulai rekaman baru membuangnya.
    await recorder.start((js) async {});
    recorder.stop();
    expect(recorder.unsavedCapture, isNotNull);
    await recorder.start((js) async {});
    expect(recorder.unsavedCapture, isNull);

    // discard() juga membuangnya.
    recorder.stop();
    expect(recorder.unsavedCapture, isNotNull);
    recorder.discard();
    expect(recorder.unsavedCapture, isNull);
    recorder.dispose();
  });

  test('token hanya di closure; slot acak sama untuk install, reinstall, uninstall', () async {
    final recorder = HarCaptureRecorder();
    String? install;
    String? again;
    String? uninstall;
    await recorder.start((js) async => install = js);
    final token = RegExp(r"\)\('([a-f0-9]+)'\)").firstMatch(install!)!.group(1)!;
    final slot = RegExp(r"SLOT='(_[a-f0-9]{16})'").firstMatch(install!)!.group(1)!;

    expect(RegExp(token).allMatches(install!).length, 1, reason: 'token hanya argumen pemanggil');
    expect(install, isNot(contains('__TOKEN__')));
    expect(install, isNot(contains('__SLOT__')));
    expect(install, isNot(contains('__wrtHar')));

    await recorder.reinstall((js) async => again = js);
    expect(again, install);

    await recorder.uninstall((js) async => uninstall = js);
    expect(uninstall, contains("SLOT='$slot'"));
    expect(uninstall, isNot(contains('__SLOT__')));

    // Perekaman berikutnya memakai token dan slot yang baru.
    String? next;
    recorder.discard();
    await recorder.start((js) async => next = js);
    expect(next, isNot(contains(slot)));
    recorder.discard();
    recorder.dispose();
  });

  test('menghitung permintaan valid yang dibuang saat batas penuh dan menandainya di HAR', () async {
    final recorder = HarCaptureRecorder();
    String? script;
    await recorder.start((js) async => script = js);
    final token = RegExp(r"\)\('([a-f0-9]+)'\)").firstMatch(script!)!.group(1)!;
    var notified = 0;
    recorder.addListener(() => notified++);
    Map<String, dynamic> msg(String url) => {
          't': token,
          'kind': 'entry',
          'data': {'u': url, 's': 200},
        };
    for (var i = 0; i < HarCaptureRecorder.maxEntries; i++) {
      recorder.onMessage(jsonEncode(msg('https://x.test/$i')));
    }
    final atFull = notified;
    expect(recorder.droppedCount, 0);

    // Pendengar diberi tahu sekali saja saat pertama kali ada yang terbuang.
    recorder.onMessage(jsonEncode(msg('https://x.test/extra-1')));
    expect(notified, atFull + 1);
    for (var i = 2; i <= 7; i++) {
      recorder.onMessage(jsonEncode(msg('https://x.test/extra-$i')));
    }
    expect(notified, atFull + 1);

    // Pesan tidak valid bukan "terbuang".
    recorder.onMessage(jsonEncode({'t': 'salah', 'kind': 'entry', 'data': {'u': 'https://x.test/z'}}));
    recorder.onMessage(jsonEncode(msg('file:///private')));
    expect(recorder.entryCount, HarCaptureRecorder.maxEntries);
    expect(recorder.droppedCount, 7);

    final capture = recorder.stop();
    expect(capture.dropped, 7);
    expect(recorder.droppedCount, 0);
    final log = (jsonDecode(HarCaptureRecorder.toHarJson(capture)) as Map<String, dynamic>)['log']
        as Map<String, dynamic>;
    expect(log['_wrtDroppedEntries'], 7);
    recorder.dispose();
  });

  test('HAR tanpa entri terbuang tidak memuat penanda _wrtDroppedEntries', () async {
    final recorder = HarCaptureRecorder();
    String? script;
    await recorder.start((js) async => script = js);
    final token = RegExp(r"\)\('([a-f0-9]+)'\)").firstMatch(script!)!.group(1)!;
    recorder.onMessage(jsonEncode({
      't': token,
      'kind': 'entry',
      'data': {'u': 'https://x.test/ok', 's': 200},
    }));
    final capture = recorder.stop();
    expect(capture.dropped, 0);
    final log = (jsonDecode(HarCaptureRecorder.toHarJson(capture)) as Map<String, dynamic>)['log']
        as Map<String, dynamic>;
    expect(log.containsKey('_wrtDroppedEntries'), isFalse);
    recorder.dispose();
  });

  group('perekaman awal-dokumen, cakupan trafik, dan isi body', () {
    Future<({HarCaptureRecorder rec, String token})> begin() async {
      final rec = HarCaptureRecorder();
      String? script;
      await rec.start((js) async => script = js);
      final token = RegExp(r"\)\('([a-f0-9]+)'\)").firstMatch(script!)!.group(1)!;
      return (rec: rec, token: token);
    }

    void send(HarCaptureRecorder rec, String token, Map<String, dynamic> data) {
      rec.onMessage(jsonEncode({'t': token, 'kind': 'entry', 'data': data}));
    }

    String now() => DateTime.now().toUtc().toIso8601String();

    Map<String, dynamic> sub(Map<String, dynamic> e, String key) => e[key] as Map<String, dynamic>;

    test('installScript: kosong bila tidak merekam, sama dengan skrip start, kosong lagi setelah stop', () async {
      final rec = HarCaptureRecorder();
      expect(rec.installScript, isEmpty);
      String? script;
      await rec.start((js) async => script = js);
      expect(rec.installScript, script);
      expect(rec.installScript, isNot(contains('__TOKEN__')));
      expect(rec.installScript, isNot(contains('__SLOT__')));
      rec.stop();
      expect(rec.installScript, isEmpty);
      rec.dispose();
    });

    test('JSON asli dipertahankan bila tak ada yang disamarkan; ditulis ulang + keterangan bila ada', () async {
      final b = await begin();
      const plain = '{ "a": 1,\n  "b": [1, 2] }';
      send(b.rec, b.token, {'u': 'https://x.test/a', 'm': 'POST', 's': 200, 'qb': plain, 'ct': 'application/json', 'rb': plain});
      send(b.rec, b.token, {
        'u': 'https://x.test/b',
        'm': 'POST',
        's': 200,
        'qb': '{ "password": "x", "n": 1 }',
        'ct': 'application/json',
        'rb': '{ "session": "s", "n": 1 }',
      });
      final e = b.rec.stop().entries;
      final p0 = sub(sub(e[0], 'request'), 'postData');
      expect(p0['text'], plain);
      expect(p0.containsKey('comment'), isFalse);
      expect(sub(e[0], 'request')['bodySize'], utf8.encode(plain).length);
      expect(sub(sub(e[0], 'response'), 'content')['text'], plain);
      expect(sub(sub(e[0], 'response'), 'content')['size'], utf8.encode(plain).length);
      final p1 = sub(sub(e[1], 'request'), 'postData');
      expect(p1['text'], '{"password":"[redacted]","n":1}');
      expect(p1['comment'], contains('ditulis ulang'));
      final c1 = sub(sub(e[1], 'response'), 'content');
      expect(c1['text'], '{"session":"[redacted]","n":1}');
      expect(c1['comment'], contains('ditulis ulang'));
      b.rec.dispose();
    });

    test('form urlencoded dan FormData menjadi params dengan rahasia disamarkan; berkas hanya metadata', () async {
      final b = await begin();
      send(b.rec, b.token, {
        'u': 'https://x.test/login',
        'm': 'POST',
        's': 200,
        'qb': 'user=ada&access_token=zzz&q=a%20b',
        'qf': 'urlencoded',
      });
      send(b.rec, b.token, {
        'u': 'https://x.test/upload',
        'm': 'POST',
        's': 200,
        'qp': [
          {'name': 'name', 'value': 'Ada'},
          {'name': 'password', 'value': 'p'},
          {'name': 'file', 'fileName': 'f.txt', 'contentType': 'text/plain', 'size': 3},
        ],
      });
      final e = b.rec.stop().entries;
      final f1 = sub(sub(e[0], 'request'), 'postData');
      expect(f1['mimeType'], 'application/x-www-form-urlencoded');
      expect(f1.containsKey('text'), isFalse);
      expect((f1['params'] as List).map((p) => '${p['name']}=${p['value']}'),
          ['user=ada', 'access_token=[redacted]', 'q=a b']);
      final f2 = sub(sub(e[1], 'request'), 'postData');
      expect(f2['mimeType'], 'multipart/form-data');
      final ps = (f2['params'] as List).cast<Map<String, dynamic>>();
      expect(ps[0]['value'], 'Ada');
      expect(ps[1]['value'], '[redacted]');
      expect(ps[2]['fileName'], 'f.txt');
      expect(ps[2].containsKey('value'), isFalse);
      expect(ps[2]['comment'], contains('berkas'));
      b.rec.dispose();
    });

    test('body dan respons yang dilewati/dipotong diberi keterangan', () async {
      final b = await begin();
      send(b.rec, b.token, {'u': 'https://x.test/1', 'm': 'POST', 's': 200, 'qs': {'why': 'blob', 'n': 4}});
      send(b.rec, b.token, {'u': 'https://x.test/2', 'm': 'POST', 's': 200, 'qb': 'hello world'});
      send(b.rec, b.token, {'u': 'https://x.test/3', 's': 200, 'ct': 'text/html', 'rl': 1234});
      send(b.rec, b.token, {'u': 'https://x.test/4', 's': 200, 'ct': 'application/json', 'rl': 999999, 'rc': 'cut', 'rb': null});
      send(b.rec, b.token, {'u': 'https://x.test/5', 's': 200, 'ct': 'application/json', 'rb': '{"ok":true}'});
      send(b.rec, b.token, {'u': 'https://x.test/6', 's': 200, 'ct': 'application/json', 'rc': 'type:blob'});
      send(b.rec, b.token, {'u': 'https://x.test/7', 's': 200, 'ct': 'application/json', 'rb': '{bukan json'});
      final e = b.rec.stop().entries;
      final p1 = sub(sub(e[0], 'request'), 'postData');
      expect(p1['text'], '');
      expect(p1['comment'], contains('Blob'));
      expect(sub(e[0], 'request')['bodySize'], 4);
      final p2 = sub(sub(e[1], 'request'), 'postData');
      expect(p2['comment'], contains('bukan JSON'));
      expect(sub(e[1], 'request')['bodySize'], 11);
      final c3 = sub(sub(e[2], 'response'), 'content');
      expect(c3['comment'], contains('bukan JSON'));
      expect(c3['size'], 1234);
      expect(sub(e[2], 'response')['bodySize'], 1234);
      final c4 = sub(sub(e[3], 'response'), 'content');
      expect(c4.containsKey('text'), isFalse);
      expect(c4['size'], 999999);
      expect(c4['comment'], allOf(contains('dipotong'), contains('999999')));
      final c5 = sub(sub(e[4], 'response'), 'content');
      expect(c5['text'], '{"ok":true}');
      expect(c5['size'], 11);
      expect(sub(sub(e[5], 'response'), 'content')['comment'], contains('blob'));
      expect(sub(sub(e[6], 'response'), 'content')['comment'], contains('tidak valid'));
      b.rec.dispose();
    });

    test('WebSocket: skema wss diterima, pesan JSON disamarkan, biner/non-JSON hanya ukuran', () async {
      final b = await begin();
      send(b.rec, b.token, {
        'k': 'ws',
        'u': 'wss://a.test/socket?x=1',
        'm': 'GET',
        's': 101,
        'ms': 50,
        'wn': {'sent': 2, 'recv': 2, 'cut': false},
        'wm': [
          {'type': 'send', 'time': 1.5, 'opcode': 1, 'len': 7, 'data': '{"a":1}'},
          {'type': 'receive', 'time': 2.0, 'opcode': 1, 'len': 19, 'data': '{"token":"s","v":2}'},
          {'type': 'send', 'time': 3.0, 'opcode': 2, 'len': 5, 'data': null},
          {'type': 'receive', 'time': 4.0, 'opcode': 1, 'len': 5, 'data': 'plain'},
        ],
      });
      final e = b.rec.stop().entries.single;
      expect(e['_resourceType'], 'websocket');
      expect(sub(e, 'request')['url'], 'wss://a.test/socket?x=1');
      expect(sub(e, 'response')['status'], 101);
      expect(sub(e, '_wrtWebSocket')['sent'], 2);
      expect(sub(e, '_wrtWebSocket')['received'], 2);
      final m = (e['_webSocketMessages'] as List).cast<Map<String, dynamic>>();
      expect(m, hasLength(4));
      expect(m[0]['data'], '{"a":1}');
      expect(m[0].containsKey('_wrtNote'), isFalse);
      expect(m[1]['data'], '{"token":"[redacted]","v":2}');
      expect(m[1]['_wrtNote'], contains('ditulis ulang'));
      expect(m[2]['data'], '');
      expect(m[2]['opcode'], 2);
      expect(m[2]['_length'], 5);
      expect(m[2]['_wrtNote'], contains('biner'));
      expect(m[3]['data'], '');
      expect(m[3]['_wrtNote'], contains('bukan JSON'));
      b.rec.dispose();
    });

    test('sendBeacon dan dokumen dicatat dengan jenisnya', () async {
      final b = await begin();
      send(b.rec, b.token, {'k': 'beacon', 'u': 'https://a.test/b', 'm': 'POST', 's': 0, 'qb': '{"x":1}', 'ok': true});
      send(b.rec, b.token, {'k': 'doc', 'u': 'https://site.test/p', 'm': 'GET', 's': 200, 'ct': 'text/html', 'ms': 123, 'rl': 900});
      final e = b.rec.stop().entries;
      expect(e[0]['_resourceType'], 'ping');
      expect(sub(sub(e[0], 'request'), 'postData')['text'], '{"x":1}');
      expect(sub(sub(e[0], 'response'), 'content')['comment'], contains('sendBeacon'));
      expect(e[1]['_resourceType'], 'document');
      expect(sub(e[1], 'response')['status'], 200);
      expect(sub(sub(e[1], 'response'), 'content')['size'], 900);
      expect(sub(sub(e[1], 'response'), 'content')['comment'], contains('dokumen'));
      b.rec.dispose();
    });

    test('addResource: mencatat resource dari onLoadResource, abaikan saat tidak merekam / bukan http', () async {
      final idle = HarCaptureRecorder();
      idle.addResource(url: 'https://cdn.test/a.png', initiatorType: 'img', durationMs: 5);
      expect(idle.entryCount, 0);
      idle.dispose();

      final b = await begin();
      b.rec.addResource(url: 'https://cdn.test/a.png?token=1&w=2', initiatorType: 'img', durationMs: 20);
      b.rec.addResource(url: 'data:image/png;base64,AAAA', initiatorType: 'img', durationMs: 1);
      b.rec.addResource(url: 'blob:https://x.test/abc', initiatorType: 'img', durationMs: 1);
      expect(b.rec.entryCount, 1);
      final e = b.rec.stop().entries.single;
      expect(e['_resourceType'], 'image');
      expect(e['_wrtSource'], 'onLoadResource');
      expect(e['time'], 20);
      expect(sub(e, 'request')['url'], 'https://cdn.test/a.png?token=%5Bredacted%5D&w=2');
      expect(sub(e, 'response')['status'], 0);
      expect(sub(sub(e, 'response'), 'content')['mimeType'], 'image/png');
      expect(sub(sub(e, 'response'), 'content')['comment'], contains('onLoadResource'));
      b.rec.dispose();
    });

    test('resourceTypeFor memetakan initiator dan ekstensi', () {
      Uri u(String s) => Uri.parse(s);
      expect(HarCaptureRecorder.resourceTypeFor('css', u('https://a.test/f.woff2')), 'font');
      expect(HarCaptureRecorder.resourceTypeFor('css', u('https://a.test/bg.jpg')), 'image');
      expect(HarCaptureRecorder.resourceTypeFor('link', u('https://a.test/s.css')), 'stylesheet');
      expect(HarCaptureRecorder.resourceTypeFor('script', u('https://a.test/x')), 'script');
      expect(HarCaptureRecorder.resourceTypeFor('iframe', u('https://a.test/')), 'document');
      expect(HarCaptureRecorder.resourceTypeFor('other', u('https://a.test/v.mp4')), 'media');
      expect(HarCaptureRecorder.resourceTypeFor('other', u('https://a.test/x')), 'other');
    });

    test('fetch/XHR yang sama tidak ganda, apa pun urutan datangnya, dan dicocokkan satu lawan satu', () async {
      final b = await begin();
      // Hook lebih dulu, onLoadResource menyusul.
      send(b.rec, b.token, {'u': 'https://api.test/x', 'm': 'GET', 's': 200, 'ts': now()});
      b.rec.addResource(url: 'https://api.test/x', initiatorType: 'fetch', durationMs: 10);
      expect(b.rec.entryCount, 1);
      // onLoadResource lebih dulu, hook menyusul: placeholder diganti entri lengkap.
      b.rec.addResource(url: 'https://api.test/y', initiatorType: 'xmlhttprequest', durationMs: 10);
      expect(b.rec.entryCount, 2);
      send(b.rec, b.token, {'u': 'https://api.test/y', 'm': 'GET', 's': 201, 'ts': now()});
      expect(b.rec.entryCount, 2);
      // Dua permintaan identik: dua hook + dua resource tetap dua entri; yang ketiga baru.
      send(b.rec, b.token, {'u': 'https://api.test/z', 'm': 'GET', 's': 200, 'ts': now()});
      send(b.rec, b.token, {'u': 'https://api.test/z', 'm': 'GET', 's': 200, 'ts': now()});
      b.rec.addResource(url: 'https://api.test/z', initiatorType: 'fetch', durationMs: 5);
      b.rec.addResource(url: 'https://api.test/z', initiatorType: 'fetch', durationMs: 5);
      expect(b.rec.entryCount, 4);
      b.rec.addResource(url: 'https://api.test/z', initiatorType: 'fetch', durationMs: 5);
      expect(b.rec.entryCount, 5);
      // Gambar tidak pernah dicocokkan dengan hook.
      b.rec.addResource(url: 'https://api.test/x', initiatorType: 'img', durationMs: 5);
      expect(b.rec.entryCount, 6);
      final e = b.rec.stop().entries;
      final y = e.firstWhere((x) => sub(x, 'request')['url'] == 'https://api.test/y');
      expect(y.containsKey('_wrtSource'), isFalse);
      expect(sub(y, 'response')['status'], 201);
      b.rec.dispose();
    });
  });

  group('kelengkapan format HAR', () {
    Future<({HarCaptureRecorder rec, String token})> begin({String? url, String? title}) async {
      final rec = HarCaptureRecorder();
      String? script;
      await rec.start((js) async => script = js, url: url, title: title);
      final token = RegExp(r"\)\('([a-f0-9]+)'\)").firstMatch(script!)!.group(1)!;
      return (rec: rec, token: token);
    }

    void send(HarCaptureRecorder rec, String token, Map<String, dynamic> data) {
      rec.onMessage(jsonEncode({'t': token, 'kind': 'entry', 'data': data}));
    }

    Map<String, dynamic> sub(Map<String, dynamic> e, String key) => e[key] as Map<String, dynamic>;
    Map<String, dynamic> logOf(HarCaptureData c, {String appVersion = ''}) =>
        HarCaptureRecorder.document(c, appVersion: appVersion)['log'] as Map<String, dynamic>;
    String now() => DateTime.now().toUtc().toIso8601String();
    Future<void> pause() => Future<void>.delayed(const Duration(milliseconds: 30));

    test('satu page per navigasi, pageref mengikuti waktu mulai entri', () async {
      final b = await begin(url: 'https://a.test/one?token=1', title: 'Satu');
      await pause();
      send(b.rec, b.token, {'u': 'https://a.test/api1', 's': 200, 'ts': now()});
      await pause();
      b.rec.navigated('https://b.test/two');
      b.rec.navigated('https://b.test/two'); // event ganda: tidak membuat page baru
      b.rec.pageLoaded(title: 'Dua');
      await pause();
      send(b.rec, b.token, {'u': 'https://b.test/api2', 's': 200, 'ts': now()});
      final log = logOf(b.rec.stop());
      final pages = (log['pages'] as List).cast<Map<String, dynamic>>();
      expect(pages, hasLength(2));
      expect(pages.map((p) => p['id']), ['wrt-page-1', 'wrt-page-2']);
      expect(pages.map((p) => p['title']), ['Satu', 'Dua']);
      expect(pages[0]['_url'], 'https://a.test/one?token=%5Bredacted%5D');
      expect(pages[1]['_url'], 'https://b.test/two');
      expect(sub(pages[0], 'pageTimings')['onLoad'], -1);
      expect(sub(pages[1], 'pageTimings')['onLoad'], greaterThanOrEqualTo(0));
      final entries = (log['entries'] as List).cast<Map<String, dynamic>>();
      expect(entries.map((e) => e['pageref']), ['wrt-page-1', 'wrt-page-2']);
      b.rec.dispose();
    });

    test('tanpa navigasi: satu page bawaan dan semua entri merujuknya; entri lama jatuh ke page pertama', () async {
      final b = await begin();
      send(b.rec, b.token, {'u': 'https://a.test/x', 's': 200, 'ts': '2020-01-01T00:00:00Z'});
      final log = logOf(b.rec.stop());
      final pages = (log['pages'] as List).cast<Map<String, dynamic>>();
      expect(pages.single['id'], 'wrt-page-1');
      expect(pages.single['title'], 'WRT Web capture');
      expect((log['entries'] as List).single['pageref'], 'wrt-page-1');
      b.rec.dispose();
    });

    test('versi creator diambil dari parameter, bukan tulisan manual', () async {
      final b = await begin();
      final cap = b.rec.stop();
      expect(sub(logOf(cap, appVersion: '9.8.7+6'), 'creator')['version'], '9.8.7+6');
      expect(sub(logOf(cap), 'creator')['version'], 'unknown');
      expect(HarCaptureRecorder.toHarJson(cap, appVersion: '9.8.7+6'), contains('9.8.7+6'));
      b.rec.dispose();
    });

    test('header request memuat accept dan accept-language; header respons tetap daftar lama', () async {
      final b = await begin();
      send(b.rec, b.token, {
        'u': 'https://a.test/h',
        's': 200,
        'qh': [
          {'name': 'Accept', 'value': 'application/json'},
          {'name': 'accept-language', 'value': 'id'},
          {'name': 'authorization', 'value': 'Bearer x'},
          {'name': 'cookie', 'value': 'a=b'},
        ],
        'rh': [
          {'name': 'accept', 'value': 'x'},
          {'name': 'etag', 'value': 'e1'},
        ],
      });
      final e = b.rec.stop().entries.single;
      expect((sub(e, 'request')['headers'] as List).map((h) => h['name']), ['accept', 'accept-language']);
      expect((sub(e, 'response')['headers'] as List).map((h) => h['name']), ['etag']);
      b.rec.dispose();
    });

    test('httpVersion dan timings dari Resource Timing; tanpa data hanya wait', () async {
      final b = await begin();
      send(b.rec, b.token, {
        'u': 'https://a.test/t1',
        's': 200,
        'ms': 90,
        'hv': 'h2',
        'tm': {'blocked': 1, 'dns': -1, 'connect': 10, 'ssl': 5, 'wait': 20, 'receive': 3},
      });
      send(b.rec, b.token, {'u': 'https://a.test/t2', 's': 200, 'ms': 40, 'hv': 'http/1.1'});
      send(b.rec, b.token, {'u': 'https://a.test/t3', 's': 200, 'ms': 40, 'hv': 'aneh'});
      final e = b.rec.stop().entries;
      expect(sub(e[0], 'request')['httpVersion'], 'HTTP/2.0');
      expect(sub(e[0], 'response')['httpVersion'], 'HTTP/2.0');
      final t = sub(e[0], 'timings');
      expect(t['blocked'], 1);
      expect(t['dns'], -1);
      expect(t['connect'], 10);
      expect(t['ssl'], 5);
      expect(t['send'], -1);
      expect(t['wait'], 20);
      expect(t['receive'], 3);
      expect(sub(e[1], 'request')['httpVersion'], 'HTTP/1.1');
      expect(sub(e[1], 'timings').containsKey('blocked'), isFalse);
      expect(sub(e[1], 'timings')['wait'], 40);
      expect(sub(e[2], 'response')['httpVersion'], '');
      b.rec.dispose();
    });
  });
}
