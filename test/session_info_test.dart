import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/identity_profile.dart';
import 'package:wrt_flutter/services/session_info.dart';

IdentityRow _row(List<IdentityRow> rows, String label) =>
    rows.firstWhere((r) => r.label == label);

void main() {
  group('parseUrl', () {
    test('parameter dikenali selalu muncul lebih dulu, yang tidak ada = kosong', () {
      final ids = SessionInfo.parseUrl(
          'https://example.com/play?ot=abc123&x=1&ops=TOKENTOKEN&__sv=2');
      expect(ids.take(6).map((e) => e.name).toList(),
          ['ot', 'ops', 'ao', 'or', '__hv', '__sv']);
      expect(ids[0].value, 'abc123');
      expect(ids[1].value, 'TOKENTOKEN');
      expect(ids[2].present, isFalse); // ao
      expect(ids[3].present, isFalse); // or
      expect(ids[4].present, isFalse); // __hv
      expect(ids[5].value, '2');
      final other = ids.last;
      expect(other.name, 'x');
      expect(other.known, isFalse);
    });

    test('nilai ganda dan persen-enkode', () {
      final ids = SessionInfo.parseUrl('https://e.com/?ot=a%20b&ot=c');
      final ot = ids.where((e) => e.name == 'ot' && e.present).toList();
      expect(ot.map((e) => e.value).toList(), ['a b', 'c']);
    });

    test('tanpa query atau URL rusak tidak melempar galat', () {
      expect(SessionInfo.parseUrl('https://e.com/').where((e) => e.present),
          isEmpty);
      expect(() => SessionInfo.parseUrl('http://[bad'), returnsNormally);
      expect(() => SessionInfo.parseUrl('https://e.com/?ot=%ZZ'),
          returnsNormally);
    });
  });

  group('maskToken & stripQuery', () {
    test('masking', () {
      expect(SessionInfo.maskToken(''), '(kosong)');
      expect(SessionInfo.maskToken('abc'), '•••');
      expect(SessionInfo.maskToken('0123456789abcdef'),
          '0123…ef (16 karakter)');
    });

    test('stripQuery membuang query dan fragmen', () {
      expect(SessionInfo.stripQuery('https://e.com:8443/a/b?ot=SECRET#frag'),
          'https://e.com:8443/a/b');
      expect(SessionInfo.stripQuery('bukan url'), '');
    });
  });

  group('parseProbe', () {
    test('JSON valid dan tidak valid', () {
      expect(SessionInfo.parseProbe('{"ua":"x"}')?['ua'], 'x');
      expect(SessionInfo.parseProbe('bukan json'), isNull);
      expect(SessionInfo.parseProbe('[1,2]'), isNull);
    });
  });

  group('buildRows', () {
    const profile = IdentityProfile(id: 'p1', name: 'Uji');

    test('14 baris sesuai tabel Identitas / Sumber', () {
      final rows = SessionInfo.buildRows(
        profile: profile,
        live: null,
        urlIds: SessionInfo.parseUrl('https://e.com/'),
        desktopMode: false,
        proxyActive: false,
      );
      expect(rows.map((r) => r.label).toList(), [
        'Cookie ID',
        'Session ID',
        'Local Storage ID',
        'WebView ID',
        'User-Agent',
        'Android ID',
        'Advertising ID',
        'IP Address',
        'Browser Fingerprint',
        'Canvas / WebGL Fingerprint',
        'Screen Resolution',
        'Account ID',
        'Player ID',
        'Server-side Device ID',
      ]);
      expect(_row(rows, 'Android ID').status, ExposureStatus.notReadable);
      expect(_row(rows, 'Advertising ID').status, ExposureStatus.notReadable);
      expect(_row(rows, 'Cookie ID').status, ExposureStatus.possible);
    });

    test('nilai live dipakai: cookie, WebView, storage, layar', () {
      final live = SessionInfo.parseProbe('''{
        "ua":"Mozilla/5.0 (Linux; Android 14; wv) AppleWebKit/537.36 Chrome/121.0.0.0 Mobile Safari/537.36",
        "sw":412,"sh":915,"dpr":2.6,"depth":24,
        "cookieNames":["sessionid","_ga"],
        "lsKeys":["device_id","theme"],"ssKeys":[],
        "webrtc":false,"canvas":"1a2b","fp":"ff00",
        "gl":{"vendor":"Qualcomm","renderer":"Adreno"}
      }''');
      final rows = SessionInfo.buildRows(
        profile: profile,
        live: live,
        urlIds: SessionInfo.parseUrl('https://e.com/?ops=SESSIONTOKEN&ot=P1'),
        desktopMode: false,
        proxyActive: true,
      );
      expect(_row(rows, 'Cookie ID').value, contains('2 cookie'));
      expect(_row(rows, 'Cookie ID').status, ExposureStatus.readable);
      expect(_row(rows, 'Session ID').value, contains('cookie sessionid'));
      expect(_row(rows, 'Session ID').value, contains('parameter URL ops'));
      expect(_row(rows, 'Local Storage ID').value, contains('device_id'));
      expect(_row(rows, 'WebView ID').value, contains('Chrome 121.0.0.0'));
      expect(_row(rows, 'Screen Resolution').value, '412×915, DPR 2.6, 24-bit');
      expect(_row(rows, 'Player ID').status, ExposureStatus.possible);
      expect(_row(rows, 'IP Address').value, contains('proxy profil'));
      expect(_row(rows, 'Browser Fingerprint').value, contains('ff00'));
      expect(_row(rows, 'Canvas / WebGL Fingerprint').value,
          contains('Adreno'));
    });

    test('sumber User-Agent: desktop, profil, asli', () {
      List<IdentityRow> build(IdentityProfile p, bool desktop) =>
          SessionInfo.buildRows(
            profile: p,
            live: const {'ua': 'UA'},
            urlIds: const [],
            desktopMode: desktop,
            proxyActive: false,
          );
      expect(_row(build(profile, true), 'User-Agent').note,
          contains('mode desktop'));
      expect(
          _row(build(profile.copyWith(userAgent: 'X'), false), 'User-Agent')
              .note,
          contains('profil WRT'));
      expect(_row(build(profile, false), 'User-Agent').note,
          contains('asli WebView'));
      expect(
          _row(build(profile.copyWith(deviceModel: 'Pixel 8'), false),
                  'User-Agent')
              .note,
          contains('model perangkat'));
    });
  });

  test('laporan menyamarkan token dan tidak memuat query', () {
    const profile = IdentityProfile(id: 'p1', name: 'Uji');
    const url = 'https://e.com/play?ops=SUPERSECRETTOKEN123';
    final ids = SessionInfo.parseUrl(url);
    final rows = SessionInfo.buildRows(
      profile: profile,
      live: null,
      urlIds: ids,
      desktopMode: false,
      proxyActive: false,
    );
    final report = SessionInfo.formatReport(
        url: url, urlIds: ids, rows: rows, profileName: 'Uji');
    expect(report, isNot(contains('SUPERSECRETTOKEN123')));
    expect(report, contains('https://e.com/play'));
    expect(report, isNot(contains('?ops')));
    expect(report, contains('ops = SUPE…23'));
  });
}
