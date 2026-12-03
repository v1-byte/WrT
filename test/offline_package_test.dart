import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/asset_downloader.dart';
import 'package:wrt_flutter/services/offline_package.dart';
import 'package:wrt_flutter/services/page_recorder.dart';

Map<String, dynamic> _snap() => {
      'url': 'https://example.com/dir/page.html?x=1',
      'title': 'T',
      'ua': 'UA',
      'html': '<html><head><link rel="stylesheet" href="css/style-0.css">'
          '<style>.b{background:url(/img/bg.png)}</style></head>'
          '<body><img src="https://cdn.example.com/a.png?v=1&amp;w=2" '
          'srcset="https://cdn.example.com/a.png?v=1&amp;w=2 1x, https://cdn.example.com/a2.png 2x">'
          '<a href="https://example.com/next">x</a></body></html>',
      'styles': [
        {
          'href': 'https://example.com/css/app.css',
          'text': '@font-face{src:url("../fonts/f.woff2")} .x{background:url(i.svg)} .d{background:url(data:image/png;base64,AAA)}',
        },
      ],
      'resources': [
        {'u': 'https://example.com/css/app.css', 'type': 'css', 'ms': 1, 'size': 1},
        {'u': 'https://api.example.com/data', 'type': 'fetch', 'ms': 1, 'size': 1},
        {'u': 'https://cdn.example.com/lib.js', 'type': 'script', 'ms': 1, 'size': 1},
      ],
      'scripts': ['https://cdn.example.com/lib.js'],
      'assets': [
        {'u': 'https://cdn.example.com/a.png?v=1&w=2', 'k': 'media'},
        {'u': 'https://cdn.example.com/a2.png', 'k': 'media'},
        {'u': 'data:image/png;base64,AAA', 'k': 'media'},
      ],
    };

void main() {
  group('collectAssetUrls', () {
    final urls = collectAssetUrls(_snap());

    test('menggabungkan DOM, skrip, resource, url() CSS dan HTML', () {
      expect(urls, containsAll([
        'https://cdn.example.com/a.png?v=1&w=2',
        'https://cdn.example.com/a2.png',
        'https://cdn.example.com/lib.js',
        'https://example.com/fonts/f.woff2',
        'https://example.com/css/i.svg',
        'https://example.com/img/bg.png',
      ]));
    });

    test('melewati stylesheet yang sudah di css/, fetch/XHR, dan data:', () {
      expect(urls, isNot(contains('https://example.com/css/app.css')));
      expect(urls, isNot(contains('https://api.example.com/data')));
      expect(urls.any((u) => u.startsWith('data:')), isFalse);
    });

    test('tanpa duplikat', () {
      expect(urls.toSet().length, urls.length);
    });
  });

  group('packageAssets', () {
    AssetResult ok(String u, String ct, [List<int> b = const [1, 2, 3]]) =>
        AssetResult(u, status: 200, bytes: b, contentType: ct);

    final results = [
      ok('https://cdn.example.com/a.png?v=1&w=2', 'image/png'),
      ok('https://cdn.example.com/a2.png', 'image/png'),
      ok('https://example.com/fonts/f.woff2', 'font/woff2'),
      ok('https://example.com/img/bg.png', 'image/png'),
      const AssetResult('https://example.com/css/i.svg', status: 404, error: 'HTTP 404'),
    ];
    final pkg = packageAssets(_snap(), results);

    test('HTML: atribut dan srcset diarahkan ke berkas lokal', () {
      expect(pkg.html, contains('src="assets/000-a.png"'));
      expect(pkg.html, contains('assets/001-a2.png 2x'));
      expect(pkg.html, contains('url(assets/003-bg.png)'));
      expect(pkg.html, contains('href="https://example.com/next"'));
    });

    test('CSS: url() relatif ke stylesheet, awalan ../, data: dibiarkan', () {
      final css = pkg.css.single;
      expect(css, contains('url("../assets/002-f.woff2")'));
      expect(css, contains('url(i.svg)')); // gagal diunduh -> tetap
      expect(css, contains('url(data:image/png;base64,AAA)'));
    });

    test('manifest dan hitungan', () {
      expect(pkg.downloaded, 4);
      expect(pkg.failed, 1);
      expect(pkg.manifest.last['error'], 'HTTP 404');
      expect(jsonEncode(pkg.manifest), isNot(contains('v=1')));
    });

    test('ZIP memuat aset dan manifest', () {
      final rec = RecordingData(
        snapshot: _snap(),
        requests: const [],
        startedAt: DateTime.utc(2026),
        endedAt: DateTime.utc(2026),
      );
      final zip = ZipDecoder().decodeBytes(buildRecordingZip(rec, offline: pkg));
      final names = zip.files.map((f) => f.name).toSet();
      expect(names, containsAll(['assets/000-a.png', 'assets/002-f.woff2', 'data/assets.json']));
      final page = jsonDecode(utf8.decode(
          zip.files.firstWhere((f) => f.name == 'data/page.json').content as List<int>)) as Map;
      expect(page['counts']['assetsDownloaded'], 4);
      expect(page['counts']['assetsFailed'], 1);
    });
  });

  test('assetFileName: bersihkan nama dan tambah ekstensi dari content-type', () {
    expect(assetFileName(7, 'https://x.test/a/logo', 'image/png'), '007-logo.png');
    expect(assetFileName(0, 'https://x.test/', null), '000-file');
    expect(assetFileName(1, 'https://x.test/a b?.js', null), '001-a-b');
  });

  group('keamanan unduhan', () {
    test('isBlockedHost memblokir jaringan lokal', () {
      for (final h in [
        'localhost', 'router.local', '127.0.0.1', '10.0.0.5', '192.168.1.1',
        '172.16.0.1', '169.254.1.1', '100.64.0.1', '0.0.0.0', '::1', 'fd00::1',
      ]) {
        expect(isBlockedHost(h), isTrue, reason: h);
      }
      for (final h in ['example.com', '8.8.8.8', '172.32.0.1']) {
        expect(isBlockedHost(h), isFalse, reason: h);
      }
    });

    test('AssetProxy.fromProfile: HTTP ok, lainnya gagal tertutup', () {
      expect(AssetProxy.fromProfile('').viaProxy, isFalse);
      expect(AssetProxy.fromProfile('').usable, isTrue);
      final http = AssetProxy.fromProfile('http://198.51.100.7:8080');
      expect(http.usable && http.viaProxy, isTrue);
      expect(http.port, 8080);
      expect(AssetProxy.fromProfile('socks5://1.2.3.4:1080').usable, isFalse);
      expect(AssetProxy.fromProfile('https://1.2.3.4:443').usable, isFalse);
      expect(AssetProxy.fromProfile('u:p@1.2.3.4:80').usable, isFalse);
      expect(AssetProxy.fromProfile('ngawur').usable, isFalse);
    });

    test('httpAssetFetcher menolak host privat tanpa menyambung', () async {
      final f = httpAssetFetcher(
        lookup: (_) async => [InternetAddress('192.168.0.9')],
      );
      final r1 = await f(Uri.parse('http://192.168.0.9/x'));
      expect(r1.error, contains('diblokir'));
      final r2 = await f(Uri.parse('https://rebind.example.com/x'));
      expect(r2.error, contains('diblokir'));
    });
  });

  group('downloadAssets', () {
    test('batas jumlah dan total ukuran', () async {
      final urls = [for (var i = 0; i < 5; i++) 'https://x.test/$i'];
      final res = await downloadAssets(
        urls,
        maxAssets: 4,
        maxTotalBytes: 25,
        concurrency: 1,
        fetch: (u) async =>
            AssetResult(u.toString(), status: 200, bytes: List.filled(10, 0)),
      );
      expect(res.length, 5);
      expect(res.where((r) => r.ok).length, 2); // 10 + 10, ketiga melebihi 25
      expect(res[2].error, contains('total'));
      expect(res[4].error, contains('jumlah'));
    });

    test('galat fetcher tidak menjatuhkan semuanya, progres dilaporkan', () async {
      var last = 0;
      final res = await downloadAssets(
        ['https://a.test/1', 'https://a.test/2'],
        fetch: (u) async {
          if (u.path == '/1') throw StateError('boom');
          return AssetResult(u.toString(), status: 200, bytes: [1]);
        },
        onProgress: (d, t) => last = d,
      );
      expect(res[0].ok, isFalse);
      expect(res[1].ok, isTrue);
      expect(last, 2);
    });
  });

  group('kode JS dan putaran kedua', () {
    Map<String, dynamic> snapJs() => {
          ..._snap(),
          'htmlJs': '<html><body><script src="https://cdn.example.com/lib.js"></script>'
              '<script>var a=1;</script></body></html>',
          'inlineScripts': [
            {'type': '', 'text': 'var cfg="https:\\/\\/cdn.example.com\\/img\\/x.png?z=1";'},
          ],
        };

    test('JS eksternal masuk js/, HTML dengan skrip diarahkan ke berkas lokal', () {
      final pkg = packageAssets(snapJs(), [
        AssetResult('https://cdn.example.com/lib.js',
            status: 200, bytes: utf8.encode('var x=1;'), contentType: 'application/javascript'),
        AssetResult('https://cdn.example.com/a2.png',
            status: 200, bytes: const [1], contentType: 'image/png'),
      ]);
      expect(pkg.assets[0].file, 'js/000-lib.js');
      expect(pkg.assets[1].file, 'assets/001-a2.png');
      expect(pkg.htmlJs, contains('<script src="js/000-lib.js">'));
      expect(pkg.htmlJs, contains('var a=1;')); // skrip inline utuh
      expect(pkg.html, isNot(contains('<script')));
    });

    test('ZIP memuat index-with-scripts.html dan js/inline-N.js', () {
      final rec = RecordingData(
        snapshot: snapJs(),
        requests: const [],
        startedAt: DateTime.utc(2026),
        endedAt: DateTime.utc(2026),
      );
      // tanpa unduh aset pun, kode JS tetap tersimpan
      final zip = ZipDecoder().decodeBytes(buildRecordingZip(rec));
      final names = zip.files.map((f) => f.name).toSet();
      expect(names, containsAll(['index-with-scripts.html', 'js/inline-0.js']));
      final inline = utf8.decode(
          zip.files.firstWhere((f) => f.name == 'js/inline-0.js').content as List<int>);
      expect(inline, contains('var cfg='));
    });

    test('discoverMoreUrls: URL di dalam JS, CSS, dan skrip inline', () {
      final found = discoverMoreUrls(
        [
          AssetResult('https://cdn.example.com/app.js',
              status: 200,
              bytes: utf8.encode('load("https://cdn.example.com/chunk.js");'
                  'img("https://img.example.com/p.webp?s=2");'),
              contentType: 'application/javascript'),
          AssetResult('https://cdn.example.com/t.css',
              status: 200,
              bytes: utf8.encode('a{background:url(https://img.example.com/bg.jpg)}'),
              contentType: 'text/css'),
          AssetResult('https://cdn.example.com/pic.png',
              status: 200,
              bytes: utf8.encode('https://ignored.example.com/z.png'),
              contentType: 'image/png'),
        ],
        snapJs(),
        {'https://cdn.example.com/chunk.js'},
      );
      expect(found, containsAll([
        'https://img.example.com/p.webp?s=2',
        'https://img.example.com/bg.jpg',
        'https://cdn.example.com/img/x.png?z=1', // dari skrip inline, \/ dinormalkan
      ]));
      expect(found, isNot(contains('https://cdn.example.com/chunk.js'))); // sudah diketahui
      expect(found.any((u) => u.contains('ignored')), isFalse); // bukan teks
    });

    test('downloadAllAssets: putaran kedua mengikuti URL dari JS, batas bersama', () async {
      final fetched = <String>[];
      final snap = {
        'url': 'https://example.com/',
        'html': '<html></html>',
        'scripts': ['https://cdn.example.com/app.js'],
      };
      final res = await downloadAllAssets(
        snap,
        fetch: (u) async {
          fetched.add(u.toString());
          if (u.path == '/app.js') {
            return AssetResult(u.toString(),
                status: 200,
                bytes: utf8.encode('x("https://cdn.example.com/late.png")'),
                contentType: 'application/javascript');
          }
          return AssetResult(u.toString(), status: 200, bytes: const [1], contentType: 'image/png');
        },
      );
      expect(fetched, ['https://cdn.example.com/app.js', 'https://cdn.example.com/late.png']);
      expect(res.length, 2);

      // batas jumlah berlaku untuk dua putaran sekaligus
      final limited = await downloadAllAssets(
        snap,
        maxAssets: 1,
        fetch: (u) async => AssetResult(u.toString(),
            status: 200,
            bytes: utf8.encode('x("https://cdn.example.com/late.png")'),
            contentType: 'application/javascript'),
      );
      expect(limited.length, 1);
    });
  });
}
