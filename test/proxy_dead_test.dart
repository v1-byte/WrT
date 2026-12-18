import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/proxy_entry.dart';

void main() {
  test('proxy ditandai mati setelah kegagalan berturut-turut mencapai batas', () {
    const p = ProxyEntry(id: 'a', host: 'h', port: 1);
    expect(p.dead, isFalse);
    final once = p.copyWith(failStreak: 1);
    expect(once.dead, isFalse);
    final twice = once.copyWith(failStreak: 2);
    expect(twice.dead, isTrue);
  });

  test('clearHealth dan tes berhasil mereset hitungan kegagalan', () {
    const p = ProxyEntry(id: 'a', host: 'h', port: 1, failStreak: 3);
    expect(p.copyWith(clearHealth: true).failStreak, 0);
    expect(p.copyWith(failStreak: 0).dead, isFalse);
  });

  test('failStreak tersimpan dan terbaca ulang lewat JSON', () {
    const p = ProxyEntry(id: 'a', host: 'h', port: 1, failStreak: 2);
    final back = ProxyEntry.fromJson(p.toJson());
    expect(back.failStreak, 2);
    expect(back.dead, isTrue);
    final clean = ProxyEntry.fromJson(const ProxyEntry(id: 'b', host: 'h', port: 1).toJson());
    expect(clean.failStreak, 0);
    expect(clean.toJson().containsKey('failStreak'), isFalse);
  });
}
