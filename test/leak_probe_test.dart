import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/leak_probe.dart';
import 'package:wrt_flutter/services/network_diagnostics.dart';
import 'package:wrt_flutter/services/proxy_resolver.dart';
import 'package:wrt_flutter/services/webview_ip_probe.dart';

ResolvedProxy px(String h) => ResolvedProxy(rule: '$h:80', host: h, port: 80, label: h);
const direct = IpResult(ip: '1.1.1.1', country: 'ID');

String trace(String ip) => 'ip=$ip\nloc=SG\n';

void main() {
  test('kandidat pertama yang mengubah IP dipilih', () async {
    final plan = ProxyPlan(true, [px('a'), px('b')]);
    final r = await probeProxies(plan, direct, (p) async => trace('9.9.9.9'));
    expect(r.chosen!.host, 'a');
    expect(r.exit!.ip, '9.9.9.9');
    expect(r.requiredFailed, isFalse);
  });

  test('kandidat pertama mati, kedua bekerja', () async {
    final plan = ProxyPlan(true, [px('a'), px('b')]);
    final r = await probeProxies(plan, direct, (p) async {
      if (p.startsWith('a')) throw const WebViewProbeException('timeout');
      return trace('9.9.9.9');
    });
    expect(r.chosen!.host, 'b');
  });

  test('semua mati: requiredFailed', () async {
    final plan = ProxyPlan(true, [px('a')]);
    final r = await probeProxies(plan, direct, (p) async => throw const WebViewProbeException('timeout'));
    expect(r.requiredFailed, isTrue);
    expect(r.chosen, isNull);
    expect(r.error, 'timeout');
  });

  test('proxy yang IP-nya sama dilaporkan (untuk dinilai gagal)', () async {
    final plan = ProxyPlan(true, [px('a')]);
    final r = await probeProxies(plan, direct, (p) async => trace('1.1.1.1'));
    expect(r.chosen!.host, 'a');
    expect(r.exit!.ip, '1.1.1.1');
  });

  test('tanpa proxy: IP keluar = IP langsung', () async {
    final r = await probeProxies(ProxyPlan.none, direct, (p) async => throw StateError('tidak boleh mengukur'));
    expect(r.exit, direct);
    expect(r.requiredFailed, isFalse);
  });

  test('skrip uji hanya menyertakan geolokasi bila diminta', () {
    expect(leakProbeScript(testGeo: true), contains('geo()'));
    expect(leakProbeScript(testGeo: false), contains("state: 'untested'"));
  });
}
