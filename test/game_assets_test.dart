import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/offline_package.dart';

void main() {
  test('collectAssetUrls: extraUrls hanya yang berekstensi aset, endpoint API dilewati', () {
    final urls = collectAssetUrls({
      'url': 'https://game.example/play',
      'extraUrls': [
        'https://game.example/sfx/jump.ogg',
        'https://game.example/bin/game.wasm?v=3',
        'https://game.example/atlas/hero.atlas',
        'https://game.example/api/score',
        'https://game.example/sfx/jump.ogg',
      ],
    });
    expect(urls, contains('https://game.example/sfx/jump.ogg'));
    expect(urls, contains('https://game.example/bin/game.wasm?v=3'));
    expect(urls, contains('https://game.example/atlas/hero.atlas'));
    expect(urls.any((u) => u.endsWith('/api/score')), isFalse);
    expect(urls.where((u) => u.endsWith('jump.ogg')).length, 1);
  });

  test('assetFileName memberi ekstensi untuk audio/wasm dari content-type', () {
    expect(assetFileName(1, 'https://a.com/snd', 'audio/ogg'), '001-snd.ogg');
    expect(assetFileName(2, 'https://a.com/core', 'application/wasm'), '002-core.wasm');
  });

  test('discoverMoreUrls menemukan audio dan wasm di dalam JS', () {
    final found = discoverMoreUrls(
      const [],
      {
        'inlineScripts': [
          {'text': 'load("https://cdn.a.com/m/bgm.mp3");load("https://cdn.a.com/c.wasm")'}
        ]
      },
      <String>{},
    );
    expect(found, containsAll(['https://cdn.a.com/m/bgm.mp3', 'https://cdn.a.com/c.wasm']));
  });
}
