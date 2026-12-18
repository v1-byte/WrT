import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/media_sniffer.dart';

void main() {
  test('classifyAssetUrl mengenali jenis dari ekstensi', () {
    expect(classifyAssetUrl('https://a.com/x/v.MP4?t=1'), AssetKind.video);
    expect(classifyAssetUrl('https://a.com/s.mp3'), AssetKind.audio);
    expect(classifyAssetUrl('https://a.com/g.obb'), AssetKind.game);
    expect(classifyAssetUrl('https://a.com/p.zip'), AssetKind.archive);
    expect(classifyAssetUrl('https://a.com/l.m3u8'), AssetKind.stream);
    expect(classifyAssetUrl('blob:https://a.com/uuid'), isNull);
    expect(classifyAssetUrl('https://a.com/halaman'), isNull);
    expect(classifyAssetUrl('ftp://a.com/v.mp4'), isNull);
  });

  test('isDirectFileUrl: gambar hanya bila diminta, stream tidak pernah', () {
    expect(isDirectFileUrl(Uri.parse('https://a.com/a.png')), isFalse);
    expect(isDirectFileUrl(Uri.parse('https://a.com/a.png'), includeImages: true), isTrue);
    expect(isDirectFileUrl(Uri.parse('https://a.com/a.m3u8'), includeImages: true), isFalse);
    expect(isDirectFileUrl(Uri.parse('https://a.com/a.pdf')), isTrue);
  });

  test('buildAssetList: dedupe, urut per jenis, nama dari path', () {
    final l = buildAssetList([
      'https://a.com/i.png',
      'https://a.com/v%20satu.mp4#t=5',
      'https://a.com/v%20satu.mp4',
      'https://a.com/h.m3u8',
      'javascript:alert(1)',
      'https://a.com/lagu.mp3',
    ]);
    expect(l.map((e) => e.kind).toList(), [
      AssetKind.video,
      AssetKind.audio,
      AssetKind.image,
      AssetKind.stream,
    ]);
    expect(l.first.name, 'v satu.mp4');
    expect(l.last.downloadable, isFalse);
  });

  test('parseCollected menerima string JSON atau List', () {
    expect(parseCollected('["https://a.com/x.mp4"]'), ['https://a.com/x.mp4']);
    expect(parseCollected(['a', 'b']), ['a', 'b']);
    expect(parseCollected('bukan json'), isEmpty);
    expect(parseCollected(null), isEmpty);
  });
}
