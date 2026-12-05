import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/leak_check.dart';
import 'package:wrt_flutter/services/network_diagnostics.dart';

const direct = IpResult(ip: '36.70.1.2', country: 'ID');
const viaProxy = IpResult(ip: '203.0.113.9', country: 'SG');

const goodPage = PagePersona(
  timezone: 'Asia/Jakarta',
  offsetMinutes: -420,
  language: 'id-ID',
  languages: ['id-ID', 'id'],
  geoState: 'ok',
  geoLat: -6.2001,
  geoLng: 106.8001,
);

LeakInputs inputs({
  IpResult? exit = viaProxy,
  String proxy = 'proxy.example:8080',
  WebRtcProbe? rtc = const WebRtcProbe(available: false),
  PagePersona? page = goodPage,
  ExpectedPersona expected = const ExpectedPersona(
    timezone: 'Asia/Jakarta',
    offsetSeconds: 25200,
    language: 'id-ID',
    lat: -6.2,
    lng: 106.8,
  ),
  bool required = false,
}) =>
    LeakInputs(
      direct: direct,
      exit: exit,
      proxyRule: proxy,
      proxyRequiredFailed: required,
      webRtc: rtc,
      dns: const DnsInfo(known: true, servers: ['8.8.8.8']),
      page: page,
      expected: expected,
      deviceTimezone: 'Asia/Jakarta',
    );

void main() {
  test('konfigurasi bersih: nilai A dan tanpa saran', () {
    final r = evaluateLeaks(inputs());
    expect(r.score, 100);
    expect(r.grade, 'A');
    expect(r.advice, isEmpty);
    expect(r.capped, isFalse);
  });

  test('proxy tidak mengubah IP: gagal dan skor dibatasi 40', () {
    final r = evaluateLeaks(inputs(exit: direct));
    expect(r.check('ip')!.status, LeakStatus.fail);
    expect(r.score, lessThanOrEqualTo(40));
    expect(r.capped, isTrue);
  });

  test('profil menuntut proxy yang mati: IP gagal', () {
    final r = evaluateLeaks(inputs(exit: null, proxy: '', required: true));
    expect(r.check('ip')!.status, LeakStatus.fail);
  });

  test('tanpa proxy: peringatan, bukan gagal', () {
    final r = evaluateLeaks(inputs(exit: direct, proxy: ''));
    expect(r.check('ip')!.status, LeakStatus.warn);
    expect(r.check('dns')!.status, LeakStatus.warn);
  });

  test('WebRTC membocorkan IP publik berbeda: gagal, skor maks 60', () {
    final rtc = WebRtcProbe.fromCandidates([
      'candidate:1 1 udp 2113937151 36.70.1.2 50000 typ srflx raddr 0.0.0.0 rport 0',
    ]);
    final r = evaluateLeaks(inputs(rtc: rtc));
    expect(r.check('webrtc')!.status, LeakStatus.fail);
    expect(r.score, lessThanOrEqualTo(60));
  });

  test('WebRTC: srflx sama dengan IP keluar dan mDNS aman', () {
    final rtc = WebRtcProbe.fromCandidates([
      'candidate:1 1 udp 2113937151 abcd-1234.local 50000 typ host',
      'candidate:2 1 udp 1677729535 203.0.113.9 50001 typ srflx',
    ]);
    expect(evaluateLeaks(inputs(rtc: rtc)).check('webrtc')!.status, LeakStatus.ok);
  });

  test('WebRTC: alamat lokal terbaca memberi peringatan', () {
    final rtc = WebRtcProbe.fromCandidates([
      'candidate:1 1 udp 2113937151 192.168.1.5 50000 typ host',
    ]);
    expect(evaluateLeaks(inputs(rtc: rtc)).check('webrtc')!.status, LeakStatus.warn);
  });

  test('zona waktu asli perangkat bocor', () {
    const page = PagePersona(
      timezone: 'Asia/Jakarta',
      offsetMinutes: -420,
      language: 'id-ID',
      geoState: 'ok',
      geoLat: -6.2,
      geoLng: 106.8,
    );
    final r = evaluateLeaks(inputs(
      page: page,
      expected: const ExpectedPersona(
        timezone: 'Europe/London',
        language: 'id-ID',
        lat: -6.2,
        lng: 106.8,
      ),
    ));
    expect(r.check('timezone')!.status, LeakStatus.fail);
  });

  test('geolokasi jauh dari target = bocor; tanpa lokasi = peringatan', () {
    const far = PagePersona(
      timezone: 'Asia/Jakarta',
      offsetMinutes: -420,
      language: 'id-ID',
      geoState: 'ok',
      geoLat: -7.5,
      geoLng: 110.0,
    );
    expect(evaluateLeaks(inputs(page: far)).check('geo')!.status, LeakStatus.fail);
    final none = evaluateLeaks(inputs(expected: const ExpectedPersona(timezone: 'Asia/Jakarta', language: 'id-ID')));
    expect(none.check('geo')!.status, LeakStatus.warn);
  });

  test('bahasa beda memberi peringatan', () {
    const page = PagePersona(
      timezone: 'Asia/Jakarta',
      offsetMinutes: -420,
      language: 'en-US',
      languages: ['en-US'],
      geoState: 'ok',
      geoLat: -6.2,
      geoLng: 106.8,
    );
    expect(evaluateLeaks(inputs(page: page)).check('language')!.status, LeakStatus.warn);
  });

  test('uji halaman gagal: tidak terukur, bukan lolos', () {
    final r = evaluateLeaks(inputs(page: null, rtc: null));
    expect(r.check('webrtc')!.status, LeakStatus.unknown);
    expect(r.incomplete, isTrue);
    expect(r.score, lessThan(100));
  });

  test('nilai huruf', () {
    expect([95, 80, 65, 45, 10].map(gradeFor), ['A', 'B', 'C', 'D', 'E']);
  });

  test('parseIceCandidate', () {
    final c = parseIceCandidate('candidate:1 1 udp 1 203.0.113.9 5000 typ srflx');
    expect(c!.address, '203.0.113.9');
    expect(c.type, 'srflx');
    expect(parseIceCandidate('rusak'), isNull);
  });

  test('laporan tidak memuat IP utuh maupun koordinat', () {
    final r = evaluateLeaks(inputs(exit: direct, proxy: ''), now: DateTime(2026, 12, 4, 10, 5));
    final t = buildLeakReportText(r, appVersion: '1.15.0');
    expect(t, isNot(contains('36.70.1.2')));
    expect(t, contains('36.70.1.x'));
    expect(t, isNot(contains('106.8')));
    expect(t, contains('2026-12-04 10:05'));
    expect(t, contains('Saran:'));
  });
}
