import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/identity_profile.dart';
import 'package:wrt_flutter/services/copilot_service.dart';
import 'package:wrt_flutter/services/page_report.dart';

void main() {
  group('extractUrl', () {
    test('mengambil URL dari kalimat dan membuang tanda baca ujung', () {
      expect(extractUrl('tolong cek https://contoh.com/a?x=1, ya'),
          'https://contoh.com/a?x=1');
      expect(extractUrl('(http://situs.id/halaman).'), 'http://situs.id/halaman');
    });

    test('menolak skema selain http/https dan teks tanpa URL', () {
      expect(extractUrl('javascript:alert(1)'), isNull);
      expect(extractUrl('ftp://x.com/file'), isNull);
      expect(extractUrl('cuma teks biasa'), isNull);
      expect(extractUrl('https://'), isNull);
    });
  });

  test('maskUrl menyembunyikan kueri dan fragmen', () {
    expect(maskUrl('https://a.com/p?token=rahasia#x'), 'https://a.com/p?…');
    expect(maskUrl('https://a.com/p'), 'https://a.com/p');
  });

  group('compareFingerprint', () {
    const profile = IdentityProfile(
      id: 'p1',
      name: 'Uji',
      userAgent: 'UA-WRT',
      platform: 'Linux armv81',
      language: 'id-ID',
      timezone: 'Asia/Jakarta',
      screenWidth: 412,
      screenHeight: 915,
      cores: 8,
      memoryGb: 8,
      blockWebRtc: true,
    );

    Map<String, dynamic> match() => {
          'ua': 'UA-WRT',
          'platform': 'Linux armv81',
          'lang': 'id-ID',
          'tz': 'Asia/Jakarta',
          'sw': 412,
          'sh': 915,
          'cores': 8,
          'mem': 8,
          'webrtc': false,
          'webdriver': false,
        };

    test('profil cocok: tanpa temuan bertanda masalah', () {
      final f = compareFingerprint(match(), profile, hasProxy: true);
      expect(f.where((e) => e.startsWith('[!]')), isEmpty);
    });

    test('mendeteksi ketidaksesuaian dan kebocoran', () {
      final o = match()
        ..['ua'] = 'UA-ASLI'
        ..['tz'] = 'Europe/Paris'
        ..['webrtc'] = true
        ..['webdriver'] = true
        ..['cores'] = 4;
      final f = compareFingerprint(o, profile, hasProxy: false);
      final bad = f.where((e) => e.startsWith('[!]')).join('\n');
      expect(bad, contains('User-Agent'));
      expect(bad, contains('Zona waktu'));
      expect(bad, contains('WebRTC'));
      expect(bad, contains('webdriver'));
      expect(bad, contains('core'));
      expect(f.any((e) => e.contains('Tanpa proxy')), isTrue);
    });

    test('layar boleh tertukar (mendatar) dan memori dibatasi 8', () {
      final o = match()
        ..['sw'] = 915
        ..['sh'] = 412;
      expect(compareFingerprint(o, profile, hasProxy: true)
          .where((e) => e.startsWith('[!]')), isEmpty);
    });

    test('renderer WebGL perangkat lunak ditandai', () {
      final o = match()..['webgl'] = {'vendor': 'Google', 'renderer': 'Google SwiftShader'};
      final f = compareFingerprint(o, profile, hasProxy: true);
      expect(f.any((e) => e.contains('WebGL')), isTrue);
    });

    test('ketidaksesuaian Client Hints dan permukaan canvas terlihat jelas', () {
      final o = match()
        ..['uaData'] = {'platform': 'Android', 'mobile': true, 'brands': 'Chrome 121'}
        ..['canvas'] = {'available': true, 'toDataURL': true};
      final findings = compareFingerprint(o, profile, hasProxy: true);
      expect(findings.any((e) => e.contains('Client Hints platform')), isTrue);
      final report = formatFingerprintReport(o, findings, profile, hasProxy: true);
      expect(report, contains('Client Hints:'));
      expect(report, contains('Canvas 2D:'));
      expect(report, contains('tidak membuktikan noise canvas aktif'));
    });
  });

  group('formatCodeReport', () {
    test('merangkum temuan otomatis dan tidak memuat nilai rahasia', () {
      final txt = formatCodeReport({
        'origin': 'https://contoh.com',
        'path': '/x',
        'hasQuery': true,
        'title': 'Judul',
        'viewport': '(tidak ada)',
        'imgNoAlt': 3,
        'pwdOnHttp': true,
        'mixed': ['http://cdn.contoh.com/a.js'],
        'blockingScripts': ['https://contoh.com/app.js'],
        'html': '<html></html>',
      }, [
        'ERROR: Uncaught TypeError x',
      ]);
      expect(txt, contains('3 gambar tanpa atribut alt'));
      expect(txt, contains('KOLOM KATA SANDI'));
      expect(txt, contains('mixed content'));
      expect(txt, contains('memblokir render'));
      expect(txt, contains('Uncaught TypeError'));
      expect(txt, contains('kueri disembunyikan'));
      expect(txt.length, lessThanOrEqualTo(8000));
    });

    test('galat pembacaan diteruskan apa adanya', () {
      expect(formatCodeReport({'err': 'boom'}, const []), contains('boom'));
    });
  });

  test('redactSecrets menyamarkan rahasia, kode lain tetap', () {
    final r = redactSecrets('var apiKey="abcdef123456"; a@b.com; total = 5;');
    expect(r, isNot(contains('abcdef123456')));
    expect(r, isNot(contains('a@b.com')));
    expect(r, contains('total = 5'));
  });

  test('formatDeepReport memuat header dan skrip', () {
    final t = formatDeepReport({
      'headers': ['cache-control: no-store'],
      'scripts': [{'name': '/app.js', 'size': 9, 'code': 'init();'}],
    });
    expect(t, contains('cache-control'));
    expect(t, contains('init();'));
  });

  test('extractAgentTask mengambil satu baris tugas', () {
    expect(extractAgentTask('Saran...\nTUGAS AGEN: ketuk tombol Terima cookie\nSelesai'),
        'ketuk tombol Terima cookie');
    expect(extractAgentTask('tidak ada tugas'), isNull);
  });

  group('URL untuk Kopilot', () {
    test('maskUrl membuang info login dan menyamarkan token di path', () {
      expect(maskUrl('https://user:pass@a.com:8443/p'), 'https://a.com:8443/p');
      final m = maskUrl('https://a.com/reset-password/Zx9Qw3Er7Ty1Ui5Op2As8Df4');
      expect(m, isNot(contains('Zx9Qw3')));
      expect(m, startsWith('https://a.com/reset-password/'));
    });

    test('redactUrl menyamarkan nilai kueri rahasia, nama dan nilai biasa tetap', () {
      final r = redactUrl('https://u:p@a.com/cari?q=sepatu&access_token=abc123&'
          'k=Zx9Qw3Er7Ty1Ui5Op2As8Df4Gh6Jk0LmNb#bagian');
      expect(r, startsWith('https://a.com/cari?'));
      expect(r, contains('q=sepatu'));
      expect(r, contains('access_token=[redacted]'));
      expect(r, isNot(contains('abc123')));
      expect(r, isNot(contains('Zx9Qw3')));
      expect(r, isNot(contains('u:p')));
      expect(r, endsWith('#…'));
    });

    test('redactUrl menolak URL tak valid dan membungkus IPv6', () {
      expect(redactUrl('bukan url'), '(URL tidak valid)');
      expect(redactUrl('http://[::1]:8080/x'), 'http://[::1]:8080/x');
    });
  });

  test('batas teks halaman satu angka untuk baca dan kirim', () {
    expect(kPageContextMaxChars, 6000);
  });

  test('prompt Kopilot lengkap dan tidak mengklaim "bukan VPN" secara mutlak', () {
    final p = CopilotChat.systemPromptForTest;
    expect(p, contains('Jawab ringkas dan jelas dalam bahasa Indonesia.'));
    expect(p, contains('jawab dalam bahasa itu'));
    expect(p, contains('mode VPN'));
    expect(p, contains('tidak mengenkripsi'));
    expect(p, isNot(contains('bukan layanan VPN pihak ketiga, dan tidak')));
    expect(p, contains('kecuali pengguna secara eksplisit meminta Anda'));
    expect(p, contains('tidak mengarahkan seluruh lalu lintas perangkat melalui VPN'));
    expect(p, isNot(contains('secara bawaan WRT tidak memakai VPN')));
  });

  test('konteks Kopilot menyamarkan teks dan mempertahankan seluruh URL/query', () {
    const context = 'URL: https://contoh.test/path?q=sepatu&access_token=secretvalue123'
        '&continued=second%20value\nTeks halaman: Bearer abcdefghijklmnop';
    final safe = CopilotChat.redactPageContext(context);
    expect(safe, contains('q=sepatu'));
    expect(safe, contains('access_token=[redacted]'));
    expect(safe, contains('continued=second%20value'));
    expect(safe, isNot(contains('secretvalue123')));
    expect(safe, isNot(contains('abcdefghijklmnop')));
    expect(safe, contains('Bearer [redacted]'));
  });
}
