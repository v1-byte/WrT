import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wrt_flutter/services/updater.dart';
import 'package:wrt_flutter/utils/app_version.dart';

final sha = sha256.convert([1, 2, 3]).toString();

Map<String, dynamic> rel({String tag = 'v1.16.0', String? digest, String body = ''}) => {
      'tag_name': tag,
      'name': 'Rilis $tag',
      'body': body,
      'prerelease': false,
      'assets': [
        {'name': 'wrt-arm64.apk', 'size': 3, 'browser_download_url': 'https://github.com/o/r/releases/download/$tag/wrt-arm64.apk', if (digest != null) 'digest': digest},
        {'name': 'wrt-universal-release.apk', 'size': 3, 'browser_download_url': 'https://github.com/o/r/releases/download/$tag/wrt-universal-release.apk', if (digest != null) 'digest': digest},
      ],
    };

void main() {
  test('parse dan banding versi', () {
    expect(parseVersion('v1.15.0+31'), [1, 15, 0, 31]);
    expect(parseVersion('1.2'), [1, 2, 0, 0]);
    expect(parseVersion('1.2.3-beta'), [1, 2, 3, 0]);
    expect(parseVersion('abc'), isNull);
    expect(compareVersions([1, 15, 0, 31], [1, 15, 0, 30]), 1);
    expect(compareVersions([1, 9, 0, 0], [1, 10, 0, 0]), -1);
  });

  test('parseRelease: pilih universal, hash dari digest', () {
    final r = parseRelease(rel(digest: 'sha256:$sha'))!;
    expect(r.assetName, 'wrt-universal-release.apk');
    expect(r.sha256, sha);
  });

  test('parseRelease: abi memilih APK split', () {
    expect(parseRelease(rel(digest: 'sha256:$sha'), abi: 'arm64')!.assetName, 'wrt-arm64.apk');
  });

  test('parseRelease: hash dari catatan rilis; tanpa hash = null', () {
    final r = parseRelease(rel(body: 'wrt-universal-release.apk  $sha'))!;
    expect(r.sha256, sha);
    expect(parseRelease(rel())!.sha256, isNull);
  });

  test('parseRelease menolak host tidak tepercaya dan tag rusak', () {
    final bad = rel(digest: 'sha256:$sha');
    (bad['assets'] as List)[0]['browser_download_url'] = 'https://evil.example/x.apk';
    (bad['assets'] as List)[1]['browser_download_url'] = 'http://github.com/x.apk';
    expect(parseRelease(bad), isNull);
    expect(parseRelease(rel(tag: 'nightly')), isNull);
  });

  test('isNewer', () {
    final r = parseRelease(rel(digest: 'sha256:$sha'))!;
    expect(isNewer('1.15.0+31', r), isTrue);
    expect(isNewer('1.16.0', r), isFalse);
  });

  test('validRepo menolak placeholder dan format salah', () {
    expect(validRepo('OWNER/wrt_flutter'), isFalse);
    expect(validRepo('a/b'), isTrue);
    expect(validRepo('a b/c'), isFalse);
    expect(validRepo('../x'), isFalse);
    expect(validRepo(kGithubRepo), isTrue);
  });

  test('checkForUpdate memakai fetcher dan mengabaikan draft', () async {
    final r = await checkForUpdate(
      (u, {headers = const {}, timeout = const Duration(seconds: 5)}) async =>
          '[{"tag_name":"v9.0.0","draft":true,"assets":[]},'
          '{"tag_name":"v1.16.0","assets":[{"name":"a.apk","size":1,"digest":"sha256:$sha","browser_download_url":"https://github.com/o/r/a.apk"}]}]',
      repo: 'o/r',
      current: '1.15.0+31',
      includePre: true,
    );
    expect(r!.tag, 'v1.16.0');
  });

  group('downloadAndVerify', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('wrt_upd'));
    tearDown(() => dir.deleteSync(recursive: true));

    ReleaseInfo info(String? h) => ReleaseInfo(
          tag: 'v1.16.0',
          name: 'x',
          notes: '',
          prerelease: false,
          assetName: 'a.apk',
          assetUrl: Uri.parse('https://github.com/o/r/a.apk'),
          size: 3,
          sha256: h,
        );

    test('hash cocok: berkas tersimpan', () async {
      final c = MockClient((_) async => http.Response.bytes([1, 2, 3], 200));
      final f = await downloadAndVerify(info(sha), dir, c);
      expect(await f.readAsBytes(), [1, 2, 3]);
    });

    test('hash beda: berkas dihapus dan galat', () async {
      final c = MockClient((_) async => http.Response.bytes([9, 9, 9], 200));
      await expectLater(downloadAndVerify(info(sha), dir, c), throwsA(isA<UpdateVerifyException>()));
      expect(File('${dir.path}/a.apk').existsSync(), isFalse);
    });

    test('tanpa hash: ditolak sebelum mengunduh', () async {
      var calls = 0;
      final c = MockClient((_) async {
        calls++;
        return http.Response.bytes([1, 2, 3], 200);
      });
      await expectLater(downloadAndVerify(info(null), dir, c), throwsA(isA<UpdateVerifyException>()));
      expect(calls, 0);
    });
  });
}
