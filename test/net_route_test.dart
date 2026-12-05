import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:wrt_flutter/models/proxy_entry.dart';
import 'package:wrt_flutter/services/net_route.dart';
import 'package:wrt_flutter/services/proxy_resolver.dart';

const httpProxy = ResolvedProxy(rule: 'proxy.example:8080', host: 'proxy.example', port: 8080, label: 'a');
const socksProxy = ResolvedProxy(rule: 'socks5://s.example:1080', host: 's.example', port: 1080, label: 'b');

void main() {
  group('planRoute', () {
    test('mode langsung selalu langsung', () {
      final t = planRoute(mode: RouteMode.direct, plan: const ProxyPlan(true, [httpProxy]));
      expect(t.kind, RouteKind.direct);
    });
    test('proxy tersedia dipakai (kandidat pertama)', () {
      final t = planRoute(mode: RouteMode.proxy, plan: const ProxyPlan(true, [socksProxy, httpProxy]));
      expect(t.kind, RouteKind.proxy);
      expect(t.proxy, socksProxy);
    });
    test('profil menuntut proxy tapi kosong: diblokir, tidak langsung', () {
      final t = planRoute(mode: RouteMode.proxy, plan: const ProxyPlan(true, []));
      expect(t.kind, RouteKind.blocked);
    });
    test('tanpa proxy sama sekali: langsung', () {
      expect(planRoute(mode: RouteMode.proxy, plan: ProxyPlan.none).kind, RouteKind.direct);
    });
  });

  test('routeModeFrom', () {
    expect(routeModeFrom('direct'), RouteMode.direct);
    expect(routeModeFrom(null), RouteMode.proxy);
    expect(routeModeFrom('x'), RouteMode.proxy);
  });

  test('dartCanProxy hanya untuk proxy HTTP polos', () {
    expect(dartCanProxy(httpProxy), isTrue);
    expect(dartCanProxy(socksProxy), isFalse);
  });

  test('fetcher menolak saat rute diblokir', () async {
    final f = routedTextFetcher(() async => const RouteTarget.blocked('mati'));
    expect(() => f(Uri.parse('https://example.com')), throwsA(isA<RouteBlockedException>()));
  });

  test('klien tile menolak saat diblokir dan saat SOCKS (tanpa koneksi)', () async {
    final blocked = RoutedHttpClient(() async => const RouteTarget.blocked('mati'));
    expect(() => blocked.get(Uri.parse('https://tile.openstreetmap.org/1/1/1.png')),
        throwsA(isA<http.ClientException>()));
    final socks = RoutedHttpClient(() async => const RouteTarget.viaProxy(socksProxy));
    expect(() => socks.get(Uri.parse('https://tile.openstreetmap.org/1/1/1.png')),
        throwsA(isA<http.ClientException>()));
  });

  test('fetcher lewat server lokal langsung', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) {
      req.response
        ..write('{"ok":true}')
        ..close();
    });
    addTearDown(() => server.close(force: true));
    final f = routedTextFetcher(() async => const RouteTarget.direct());
    final body = await f(Uri.parse('http://127.0.0.1:${server.port}/'));
    expect(body, '{"ok":true}');
  });

  test('buildDartHttpClient memakai proxy HTTP', () async {
    // Server "proxy" menerima permintaan GET absolut dan membalas.
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    String? seen;
    server.listen((req) {
      seen = req.requestedUri.toString();
      req.response
        ..write('via-proxy')
        ..close();
    });
    addTearDown(() => server.close(force: true));
    final p = ResolvedProxy(rule: '127.0.0.1:${server.port}', host: '127.0.0.1', port: server.port, label: 'lokal');
    final f = routedTextFetcher(() async => RouteTarget.viaProxy(p));
    final body = await f(Uri.parse('http://tujuan.example/jalur'));
    expect(body, 'via-proxy');
    expect(seen, contains('tujuan.example'));
  });
}
