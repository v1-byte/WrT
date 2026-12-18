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

void _send(HarCaptureRecorder rec, String token, Map<String, dynamic> data) =>
    rec.onMessage(jsonEncode({'t': token, 'kind': 'entry', 'data': {'ts': '2026-12-11T05:00:00Z', 'm': 'GET', 's': 200, ...data}}));

void main() {
  test('URL: rahasia di path dan nilai query netral disamarkan; sessionCount tidak', () {
    final u = HarCaptureRecorder.sanitizeUrl(Uri.parse(
        'https://a.test/reset-password/Ab12Cd34Ef56Gh78?sessionCount=3&id_token=x&ref=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U'));
    expect(u, isNot(contains('Ab12Cd34Ef56Gh78')));
    expect(u, isNot(contains('eyJ')));
    expect(u, contains('sessionCount=3'));
    expect(u, contains('id_token=%5Bredacted%5D'));
    // URL tanpa rahasia tidak ditulis ulang.
    expect(HarCaptureRecorder.sanitizeUrl(Uri.parse('https://a.test/p?q=a%20b')), 'https://a.test/p?q=a%20b');
  });

  test('jeda mengabaikan pesan; lanjut mencatat lagi; hapus mengosongkan entri', () async {
    final b = await _begin();
    b.rec.pause();
    _send(b.rec, b.token, {'u': 'https://a.test/1'});
    b.rec.addResource(url: 'https://a.test/x.png', initiatorType: 'img');
    expect(b.rec.entryCount, 0);
    expect(b.rec.ignoredWhilePaused, 2);
    b.rec.resume();
    _send(b.rec, b.token, {'u': 'https://a.test/2'});
    expect(b.rec.entryCount, 1);
    b.rec.clearEntries();
    expect(b.rec.entryCount, 0);
    expect(b.rec.recording, isTrue);
    _send(b.rec, b.token, {'u': 'https://a.test/3'});
    final cap = b.rec.stop();
    expect(cap.entries, hasLength(1));
    expect(b.rec.paused, isFalse);
    b.rec.dispose();
  });

  test('saring domain dan baca ulang berkas HAR', () async {
    final b = await _begin();
    _send(b.rec, b.token, {'u': 'https://a.test/1'});
    _send(b.rec, b.token, {'u': 'https://a.test/2'});
    _send(b.rec, b.token, {'u': 'https://ads.b.test/t'});
    final cap = b.rec.stop();
    expect(cap.hostCounts().first, isA<MapEntry<String, int>>());
    expect(cap.hostCounts().first.key, 'a.test');
    final f = cap.withoutHosts({'ads.b.test'});
    expect(f.entries, hasLength(2));
    expect(f.pages, isNotEmpty);
    final back = HarCaptureData.fromHarJson(HarCaptureRecorder.toHarJson(f, appVersion: '1.0'));
    expect(back.entries, hasLength(2));
    expect(() => HarCaptureData.fromHarJson('{"x":1}'), throwsFormatException);
    b.rec.dispose();
  });
}
