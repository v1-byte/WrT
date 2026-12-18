import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/proxy_entry.dart';
import 'package:wrt_flutter/models/saved_location.dart';
import 'package:wrt_flutter/services/proxy_catalog.dart';

void main() {
  const jakarta = ActiveLocation(name: 'Jakarta', lat: -6.2088, lng: 106.8456);

  test('jarak Jakarta ke Bandung masuk akal (~110-130 km)', () {
    final km = ProxyCatalog.haversineKm(-6.2088, 106.8456, -6.9175, 107.6191);
    expect(km, inInclusiveRange(100, 140));
  });

  test('terdekat dulu, tanpa lokasi di bawah dengan urutan asli', () {
    const a = ProxyEntry(id: 'a', host: '1.1.1.1', port: 80); // tanpa lokasi
    const b = ProxyEntry(
        id: 'b', host: '2.2.2.2', port: 80, locName: 'Surabaya', lat: -7.2575, lng: 112.7521);
    const c = ProxyEntry(
        id: 'c', host: '3.3.3.3', port: 80, locName: 'Bekasi', lat: -6.2383, lng: 106.9756);
    const d = ProxyEntry(id: 'd', host: '4.4.4.4', port: 80); // tanpa lokasi
    final s = ProxyCatalog.sorted(const [a, b, c, d], jakarta);
    expect(s.map((e) => e.entry.id).toList(), ['c', 'b', 'a', 'd']);
    expect(s.first.km, isNotNull);
    expect(s.last.km, isNull);
  });

  test('tanpa lokasi aktif, urutan asli dipertahankan', () {
    const a = ProxyEntry(id: 'a', host: '1.1.1.1', port: 80);
    const b = ProxyEntry(id: 'b', host: '2.2.2.2', port: 80, lat: 1, lng: 1);
    final s = ProxyCatalog.sorted(const [a, b], null);
    expect(s.map((e) => e.entry.id).toList(), ['a', 'b']);
  });

  test('lokasi ikut tersimpan di JSON, data lama tanpa lokasi tetap terbaca', () {
    const e = ProxyEntry(
        id: 'x', host: '5.5.5.5', port: 8080, locName: 'Medan', lat: 3.5952, lng: 98.6722);
    final back = ProxyEntry.decodeList(ProxyEntry.encodeList([e])).single;
    expect(back.locName, 'Medan');
    expect(back.lat, closeTo(3.5952, 1e-9));
    const old = '[{"id":"o","host":"6.6.6.6","port":80}]';
    final o = ProxyEntry.decodeList(old).single;
    expect(o.lat, isNull);
    expect(o.locName, isNull);
  });

  test('copyWith bisa menghapus lokasi', () {
    const e = ProxyEntry(id: 'x', host: '5.5.5.5', port: 80, locName: 'Medan', lat: 3, lng: 98);
    final cleared = e.copyWith(clearLocation: true);
    expect(cleared.lat, isNull);
    expect(cleared.locName, isNull);
  });
}
