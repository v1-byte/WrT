import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/agent_core.dart';

void main() {
  group('parseAgentAction', () {
    test('membaca JSON polos', () {
      final a = parseAgentAction('{"action":"tap","id":3,"reason":"buka menu"}');
      expect(a, isNotNull);
      expect(a!['action'], 'tap');
      expect(a['id'], 3);
    });

    test('membaca JSON yang dibungkus pagar kode dan teks', () {
      final a = parseAgentAction('Tentu:\n```json\n{"action":"scroll_down"}\n```');
      expect(a?['action'], 'scroll_down');
    });

    test('mengabaikan blok <think> dan memakai objek terakhir yang punya aksi', () {
      final a = parseAgentAction(
          '<think>mungkin {"action":"back"} dulu?</think>Jawab: {"action":"tap","id":2}');
      expect(a?['action'], 'tap');
      expect(a?['id'], 2);
      final b = parseAgentAction('Contoh: {"x":1} lalu {"action":"scroll_up"}');
      expect(b?['action'], 'scroll_up');
    });

    test('kurung kurawal di dalam teks JSON tidak merusak parse', () {
      final a = parseAgentAction('{"action":"type","id":4,"text":"a } b { c"}');
      expect(a?['action'], 'type');
      expect(a?['text'], 'a } b { c');
    });

    test('nama aksi yang keliru dinormalkan, navigate tetap tidak dipetakan', () {
      expect(parseAgentAction('{"action":"Click","id":1}')?['action'], 'tap');
      expect(parseAgentAction('{"action":"submit","id":1}')?['action'], 'enter');
      expect(parseAgentAction('{"action":"navigate"}')?['action'], 'navigate');
      expect(webAgentActions.contains('navigate'), isFalse);
    });

    test('menolak jawaban tanpa aksi atau bukan JSON', () {
      expect(parseAgentAction('halo'), isNull);
      expect(parseAgentAction('{"id":3}'), isNull);
      expect(parseAgentAction('{"action":""}'), isNull);
      expect(parseAgentAction('{rusak'), isNull);
    });
  });

  group('agentIsRisky', () {
    test('langkah sensitif selalu ditandai', () {
      expect(agentIsRisky('tap', label: 'tombol "Bayar sekarang"'), isTrue);
      expect(agentIsRisky('tap', label: 'tombol "Hapus akun"'), isTrue);
      expect(agentIsRisky('tap', label: 'tombol "Kirim"'), isTrue);
      expect(agentIsRisky('tap', label: 'tautan "Login"'), isTrue);
      expect(agentIsRisky('tap', label: 'tombol "Pay now"'), isTrue);
      expect(agentIsRisky('launch_app', label: 'APK "Kalkulator"'), isTrue);
      expect(agentIsRisky('type', label: 'kolom isian "Nomor PIN"'), isTrue);
      expect(agentIsRisky('enter', label: 'kolom isian "Cari"'), isTrue);
    });

    test('langkah biasa tidak ditandai', () {
      expect(agentIsRisky('tap', label: 'tautan "Berita terbaru"'), isFalse);
      expect(agentIsRisky('tap', label: 'tombol "Menu"'), isFalse);
      expect(agentIsRisky('type', label: 'kolom isian "Cari"', text: 'harga laptop'), isFalse);
      expect(agentIsRisky('scroll_down'), isFalse);
      expect(agentIsRisky('back'), isFalse);
      expect(agentIsRisky('search_apps', text: 'Kalkulator'), isFalse);
      expect(agentIsRisky('refresh_apps'), isFalse);
      expect(agentIsRisky('toggle_favorite'), isFalse);
    });

    test('kata pendek tidak salah tangkap di dalam kata lain', () {
      expect(agentIsRisky('tap', label: 'tautan "Shopping"'), isFalse);
      expect(agentIsRisky('tap', label: 'tombol "Spinach recipes"'), isFalse);
    });
  });

  test('parseElementLabels memetakan nomor ke label', () {
    final m = parseElementLabels('URL: x\n[1] tautan "Beranda"\n[2] kolom isian "Cari"\nteks');
    expect(m[1], 'tautan "Beranda"');
    expect(m[2], 'kolom isian "Cari"');
    expect(m.containsKey(3), isFalse);
  });

  test('WRT Web tidak punya aksi navigate bebas', () {
    expect(webAgentActions.contains('navigate'), isFalse);
    expect(webAgentActions.contains('open_app'), isFalse);
  });

  test('WRT Droid hanya memiliki aksi daftar aplikasi terbatas', () {
    expect(droidAgentActions, containsAll({
      'search_apps', 'refresh_apps', 'toggle_favorite', 'launch_app',
      'wait', 'done', 'ask',
    }));
    expect(droidAgentActions, isNot(contains('tap')));
    expect(droidAgentActions, isNot(contains('install_app')));
    expect(droidAgentActions, isNot(contains('settings')));
    expect(droidAgentActions, isNot(contains('change_permission')));
  });
}
