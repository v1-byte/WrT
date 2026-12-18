import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wrt_flutter/services/map_tiles.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('wrt_tiles'));
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  final url = Uri.parse('https://tile.openstreetmap.org/5/10/12.png');
  final bytes = Uint8List.fromList([1, 2, 3, 4]);

  test('fileFor menolak host asing dan path tidak aman', () {
    final c = TileDiskCache(dir);
    expect(c.fileFor(url), isNotNull);
    expect(c.fileFor(Uri.parse('https://evil.example/5/1/1.png')), isNull);
    expect(c.fileFor(Uri.parse('https://tile.openstreetmap.org/../../x.png')), isNull);
    expect(c.fileFor(Uri.parse('https://tile.openstreetmap.org/')), isNull);
  });

  test('tulis lalu baca; tile baru tidak basi', () async {
    final c = TileDiskCache(dir);
    await c.write(url, bytes);
    final hit = await c.read(url);
    expect(hit!.bytes, bytes);
    expect(hit.stale, isFalse);
  });

  test('klien: cache segar tidak memanggil jaringan', () async {
    final c = TileDiskCache(dir);
    await c.write(url, bytes);
    var calls = 0;
    final client = CachingTileClient(MockClient((_) async {
      calls++;
      return http.Response('x', 200);
    }), c);
    final res = await client.get(url);
    expect(res.bodyBytes, bytes);
    expect(calls, 0);
  });

  test('klien: miss mengambil dari jaringan lalu menyimpan', () async {
    final c = TileDiskCache(dir);
    final client = CachingTileClient(MockClient((_) async => http.Response.bytes(bytes, 200)), c);
    expect((await client.get(url)).bodyBytes, bytes);
    expect((await c.read(url))!.bytes, bytes);
  });

  test('klien: jaringan gagal memakai cache basi', () async {
    final c = TileDiskCache(dir, maxAge: Duration.zero);
    await c.write(url, bytes);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final client = CachingTileClient(MockClient((_) async => throw http.ClientException('offline')), c);
    expect((await client.get(url)).bodyBytes, bytes);
  });

  test('klien: miss + jaringan gagal melempar galat', () async {
    final c = TileDiskCache(dir);
    final client = CachingTileClient(MockClient((_) async => throw http.ClientException('offline')), c);
    expect(() => client.get(url), throwsA(isA<http.ClientException>()));
  });

  test('trim menghapus berkas tertua saat melewati batas', () async {
    final c = TileDiskCache(dir, maxBytes: 100);
    for (var i = 0; i < 5; i++) {
      await c.write(Uri.parse('https://tile.openstreetmap.org/1/1/$i.png'), Uint8List(40));
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    await c.trim();
    expect(await c.sizeBytes(), lessThanOrEqualTo(80));
  });

  test('clear mengosongkan cache', () async {
    final c = TileDiskCache(dir);
    await c.write(url, bytes);
    await c.clear();
    expect(await c.sizeBytes(), 0);
  });
}
