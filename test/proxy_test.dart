import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/identity_profile.dart';
import 'package:wrt_flutter/models/proxy_entry.dart';
import 'package:wrt_flutter/models/scenario_preset.dart';
import 'package:wrt_flutter/services/ip_guard.dart';
import 'package:wrt_flutter/services/locale_map.dart';
import 'package:wrt_flutter/services/proxy_auth.dart';
import 'package:wrt_flutter/services/proxy_resolver.dart';

ProxyEntry e(String id, {ProxyScheme s = ProxyScheme.http, bool en = true}) =>
    ProxyEntry(id: id, scheme: s, host: 'h$id.example', port: 1000, enabled: en);

void main() {
  group('parseProxyText', () {
    test('host:port, skema, dan login', () {
      expect(parseProxyText('1.2.3.4:8080')!.scheme, ProxyScheme.http);
      expect(parseProxyText('socks5://a.b:1080')!.scheme, ProxyScheme.socks5);
      expect(parseProxyText('socks5h://a.b:1080')!.scheme, ProxyScheme.socks5);
      final p = parseProxyText('u:p%40ss@a.b:3128')!;
      expect(p.credentials!.username, 'u');
      expect(p.credentials!.password, 'p@ss');
      expect(parseProxyText('[::1]:9')!.host, '::1');
    });
    test('tidak valid', () {
      expect(parseProxyText('a.b'), isNull);
      expect(parseProxyText('a.b:99999'), isNull);
      expect(parseProxyText('ftp://a.b:1'), isNull);
    });
    test('rule', () {
      expect(e('1').rule, 'h1.example:1000');
      expect(e('1', s: ProxyScheme.socks5).rule, 'socks5://h1.example:1000');
    });
    test('json tanpa kata sandi', () {
      final j = e('1').copyWith(hasAuth: true).toJson().toString();
      expect(j.contains('pass'), isFalse);
      expect(ProxyEntry.decodeList(ProxyEntry.encodeList([e('1')])).single.id, '1');
    });
  });

  group('buildProxyPlan', () {
    const base = IdentityProfile(id: 'p');
    test('tanpa proxy', () {
      final p = buildProxyPlan(profile: base, entries: [e('1')], credentials: {}, failover: true);
      expect(p.required, isFalse);
      expect(p.candidates, isEmpty);
    });
    test('pilihan dulu, lalu cadangan sesuai urutan; yang mati dilewati', () {
      final plan = buildProxyPlan(
        profile: base.copyWith(proxyId: '2'),
        entries: [e('1'), e('2'), e('3', en: false), e('4')],
        credentials: {},
        failover: true,
      );
      expect(plan.candidates.map((c) => c.entryId), ['2', '1', '4']);
    });
    test('tanpa failover hanya pilihan', () {
      final plan = buildProxyPlan(
        profile: base.copyWith(proxyId: '2'),
        entries: [e('1'), e('2')],
        credentials: {},
        failover: false,
      );
      expect(plan.candidates.map((c) => c.entryId), ['2']);
    });
    test('skip membuang proxy yang sudah gagal', () {
      final plan = buildProxyPlan(
        profile: base.copyWith(proxyId: '2'),
        entries: [e('1'), e('2')],
        credentials: {},
        failover: true,
        skip: {'2'},
      );
      expect(plan.candidates.map((c) => c.entryId), ['1']);
    });
    test('proxyId yang sudah dihapus: wajib proxy, tanpa kandidat', () {
      final plan = buildProxyPlan(
        profile: base.copyWith(proxyId: 'x'),
        entries: [],
        credentials: {},
        failover: false,
      );
      expect(plan.required, isTrue);
      expect(plan.candidates, isEmpty);
    });
    test('string lama dengan login', () {
      final plan = buildProxyPlan(
        profile: base.copyWith(proxy: 'u:p@1.2.3.4:80'),
        entries: [],
        credentials: {},
        failover: true,
      );
      expect(plan.candidates.single.credentials!.username, 'u');
      expect(plan.candidates.single.rule, '1.2.3.4:80');
    });
  });

  group('selectProxy', () {
    IpGuardVerdict ok() => const IpGuardVerdict(level: GuardLevel.ok);
    IpGuardVerdict bad() =>
        const IpGuardVerdict(level: GuardLevel.block, messages: ['mati']);
    ProxyPlan plan() => ProxyPlan(true, [
          for (final id in ['1', '2', '3'])
            ResolvedProxy(rule: id, host: id, port: 1, entryId: id, label: id)
        ]);

    test('pindah ke cadangan pertama yang sehat', () async {
      final s = await selectProxy(plan(),
          guard: (c) async => c!.entryId == '1' ? bad() : ok());
      expect(s.chosen!.entryId, '2');
      expect(s.blocked, isFalse);
    });
    test('semua mati -> blokir, bukan langsung', () async {
      final s = await selectProxy(plan(), guard: (c) async => bad());
      expect(s.blocked, isTrue);
      expect(s.chosen, isNull);
    });
    test('wajib proxy tanpa kandidat -> blokir', () async {
      final s = await selectProxy(const ProxyPlan(true, []));
      expect(s.blocked, isTrue);
    });
    test('tanpa proxy -> tidak diblokir', () async {
      final s = await selectProxy(ProxyPlan.none);
      expect(s.blocked, isFalse);
      expect(s.chosen, isNull);
    });
  });

  group('ProxyAuth.shouldAnswer', () {
    test('hanya untuk host:port proxy, sekali', () {
      ProxyAuth.use(const ResolvedProxy(
        rule: 'x', host: 'Px.Example', port: 8080, label: 'x',
        credentials: ProxyCredentials('u', 'p'),
      ));
      expect(ProxyAuth.shouldAnswer('px.example', 8080, 0), isTrue);
      expect(ProxyAuth.shouldAnswer('px.example', 8080, 1), isFalse);
      expect(ProxyAuth.shouldAnswer('situs.com', 443, 0), isFalse);
      expect(ProxyAuth.shouldAnswer('px.example', 9999, 0), isFalse);
      ProxyAuth.clear();
      expect(ProxyAuth.shouldAnswer('px.example', 8080, 0), isFalse);
    });
  });

  group('skenario', () {
    test('bahasa mengikuti zona waktu', () {
      expect(localeForTimezone('Asia/Singapore'), 'en-SG');
      expect(localeForTimezone('Asia/Tokyo'), 'ja-JP');
      expect(localeForTimezone('Mars/Olympus'), isNull);
    });
    test('preset bawaan konsisten', () {
      final sg = ScenarioPreset.defaults().firstWhere((p) => p.id == 'sg');
      expect(sg.language, 'en-SG');
      expect(sg.location.lat, closeTo(1.35, 0.01));
      final r = ScenarioPreset.decodeList(ScenarioPreset.encodeList([sg])).single;
      expect(r.timezone, 'Asia/Singapore');
    });
  });
}
