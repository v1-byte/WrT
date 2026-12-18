import 'dart:convert';

import '../models/device_profile.dart';
import 'proxy_catalog.dart';

/// Asal sebuah pilihan IP di pemilih IP (Setting profil).
enum IpSource { deviceExit, proxy, history }

/// Satu pilihan IP siap pakai untuk kolom "IP perangkat".
class IpOption {
  final String ip;
  final String title;
  final String subtitle;
  final IpSource source;

  /// Proxy asal IP ini (hanya untuk [IpSource.proxy]).
  final String? proxyId;

  /// True = IP keluar yang sudah terukur (pasti lolos kunci IP bila jalurnya
  /// dipakai). False = hanya perkiraan (mis. IP server proxy belum dites).
  final bool verified;

  const IpOption({
    required this.ip,
    required this.title,
    required this.subtitle,
    required this.source,
    this.proxyId,
    this.verified = false,
  });
}

/// Pilihan IP dari Manajer Proxy. Urutan mengikuti [items] (sudah diurutkan
/// dari yang terdekat ke lokasi aktif). Prioritas IP: IP keluar hasil tes;
/// bila belum dites, IP server proxy (bila berupa IP) ditandai belum pasti.
/// Proxy tanpa keduanya dilewati.
List<IpOption> proxyIpOptions(List<CatalogItem> items) {
  final out = <IpOption>[];
  for (final it in items) {
    final e = it.entry;
    final exit = (e.exitIp ?? '').trim();
    final host = e.host.trim();
    final country = (e.exitCountry ?? '').trim().toUpperCase();
    if (exit.isNotEmpty && DeviceProfile.ipError(exit) == null) {
      out.add(IpOption(
        ip: exit,
        title: exit,
        subtitle: [
          it.text,
          if (country.isNotEmpty) country,
          e.healthy == false ? 'tes terakhir gagal' : 'IP keluar teruji',
        ].join(' · '),
        source: IpSource.proxy,
        proxyId: e.id,
        verified: e.healthy != false,
      ));
    } else if (DeviceProfile.ipError(host) == null) {
      out.add(IpOption(
        ip: host,
        title: host,
        subtitle: '${it.text} · belum dites (IP keluar bisa berbeda)',
        source: IpSource.proxy,
        proxyId: e.id,
      ));
    }
  }
  return out;
}

/// Riwayat IP: [ip] ditaruh paling depan, tanpa duplikat, maks. [max].
/// IP tidak valid diabaikan.
List<String> pushIpHistory(List<String> list, String ip, {int max = 6}) {
  final t = ip.trim();
  if (DeviceProfile.ipError(t) != null) return List.of(list);
  return [t, ...list.where((e) => e != t)].take(max).toList();
}

/// Pembacaan toleran riwayat IP dari prefs.
List<String> decodeIpHistory(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final d = jsonDecode(raw);
    if (d is! List) return const [];
    return d
        .whereType<String>()
        .map((e) => e.trim())
        .where((e) => DeviceProfile.ipError(e) == null)
        .toSet()
        .take(6)
        .toList();
  } catch (_) {
    return const [];
  }
}
