import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wrt_flutter/services/leak_check.dart';
import 'package:wrt_flutter/services/session_history.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('safe: IP disamarkan, koordinat dibulatkan, catatan dibersihkan', () {
    final r = SessionRecord.safe(
      id: '1',
      kind: SessionKind.web,
      startedAt: DateTime(2026, 12, 4),
      exitIp: '203.0.113.77',
      country: 'sg',
      lat: -6.208812,
      lng: 106.845699,
      proxyScheme: 'SOCKS5',
      note: 'buka https://rahasia.example/a?token=1 dari 10.0.0.5',
    );
    expect(r.exitIp, '203.0.113.x');
    expect(r.country, 'SG');
    expect(r.lat, -6.21);
    expect(r.lng, 106.85);
    expect(r.proxyScheme, 'socks5');
    expect(r.note, isNot(contains('rahasia')));
    expect(r.note, isNot(contains('10.0.0.5')));
  });

  test('IP yang sudah disamarkan tidak disamarkan dua kali', () {
    final r = SessionRecord.safe(id: '1', kind: SessionKind.check, startedAt: DateTime(2026), exitIp: '203.0.113.x');
    expect(r.exitIp, '203.0.113.x');
  });

  test('fromJson membersihkan data kotor hasil impor', () {
    final r = SessionRecord.fromJson({
      'id': 'a',
      'kind': 'web',
      'startedAt': '2026-12-04T10:00:00.000',
      'exitIp': '8.8.4.4',
      'lat': -6.2088,
      'proxyScheme': 'host.rahasia:8080',
    });
    expect(r.exitIp, '8.8.4.x');
    expect(r.lat, -6.21);
    expect(r.proxyScheme, isNull);
  });

  test('simpan, akhiri, hapus', () async {
    final s = SessionHistoryService();
    await s.add(SessionRecord.safe(id: 'x', kind: SessionKind.mock, startedAt: DateTime(2026, 12, 4, 10)));
    await s.end('x', DateTime(2026, 12, 4, 11));
    var list = await s.load();
    expect(list.single.duration, const Duration(hours: 1));
    await s.remove('x');
    list = await s.load();
    expect(list, isEmpty);
  });

  test('batas 200 entri', () async {
    final s = SessionHistoryService();
    for (var i = 0; i < SessionHistoryService.maxEntries + 5; i++) {
      await s.add(SessionRecord.safe(id: '$i', kind: SessionKind.check, startedAt: DateTime(2026).add(Duration(minutes: i))));
    }
    expect((await s.load()).length, SessionHistoryService.maxEntries);
  });

  test('ekspor JSON dan CSV tidak berisi data mentah', () {
    final r = SessionRecord.safe(
      id: '1',
      kind: SessionKind.check,
      startedAt: DateTime(2026, 12, 4),
      exitIp: '203.0.113.77',
      lat: -6.2088,
      lng: 106.8456,
      proxyUsed: true,
      proxyScheme: 'http',
      score: 82,
      grade: 'B',
      checks: {'ip': 'ok', 'dns': 'bad'},
    );
    final json = exportSessionsJson([r]);
    final csv = exportSessionsCsv([r]);
    for (final t in [json, csv]) {
      expect(t, isNot(contains('203.0.113.77')));
      expect(t, isNot(contains('-6.2088')));
    }
    expect(jsonDecode(json)['sessions'], hasLength(1));
    expect(r.checks.containsKey('dns'), isFalse);
    expect(csv.split('\n').first, startsWith('mulai,'));
  });

  test('CSV mengawali nilai mirip formula dengan apostrof', () {
    final rows = [
      for (final value in ['=1+1', '+SUM(A1:A2)', '-2+3', '@SUM(A1)', '  =1+1'])
        SessionRecord.safe(
          id: value,
          kind: SessionKind.check,
          startedAt: DateTime(2026),
          note: value,
        ),
    ];
    final lines = exportSessionsCsv(rows).split('\n');
    for (var i = 0; i < rows.length; i++) {
      expect(lines[i + 1].split(',').last, "'${rows[i].note}");
    }
  });

  test('fromLeak memuat skor dan status per pemeriksaan', () {
    final report = LeakReport(
      checks: const [
        LeakCheck(id: 'ip', title: 'IP', status: LeakStatus.ok, detail: '', weight: 30),
      ],
      score: 90,
      grade: 'A',
      capped: false,
      at: DateTime(2026, 12, 4),
    );
    final r = SessionRecord.fromLeak(report, id: 'z', exitIp: '1.2.3.4', country: 'id');
    expect(r.score, 90);
    expect(r.checks['ip'], 'ok');
    expect(r.exitIp, '1.2.3.x');
  });
}
