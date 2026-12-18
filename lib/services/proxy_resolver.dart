import '../models/identity_profile.dart';
import '../models/proxy_entry.dart';
import 'ip_guard.dart';

/// Proxy yang siap dipakai: aturan untuk WebView + kredensial (bila ada).
class ResolvedProxy {
  final String rule;
  final String host;
  final int port;
  final ProxyCredentials? credentials;

  /// Id entri daftar; null untuk proxy string lama di profil.
  final String? entryId;
  final String label;

  const ResolvedProxy({
    required this.rule,
    required this.host,
    required this.port,
    this.credentials,
    this.entryId,
    required this.label,
  });
}

/// Rencana proxy untuk satu profil. [required] = profil menuntut proxy, jadi
/// tanpa kandidat yang bekerja halaman TIDAK boleh dimuat (gagal tertutup).
class ProxyPlan {
  final bool required;
  final List<ResolvedProxy> candidates;
  const ProxyPlan(this.required, this.candidates);
  static const none = ProxyPlan(false, []);
}

/// Menyusun urutan kandidat (murni, tanpa jaringan):
/// 1. proxy pilihan profil ([IdentityProfile.proxyId]) bila aktif,
/// 2. bila [failover]: proxy aktif lain sesuai urutan daftar,
/// 3. tanpa proxyId: string lama di [IdentityProfile.proxy].
/// Tidak pernah menambahkan "tanpa proxy" sebagai cadangan.
ProxyPlan buildProxyPlan({
  required IdentityProfile profile,
  required List<ProxyEntry> entries,
  required Map<String, ProxyCredentials> credentials,
  required bool failover,
  Set<String> skip = const {},
}) {
  ResolvedProxy fromEntry(ProxyEntry e) => ResolvedProxy(
        rule: e.rule,
        host: e.host,
        port: e.port,
        credentials: credentials[e.id],
        entryId: e.id,
        label: e.label,
      );

  final id = profile.proxyId.trim();
  if (id.isNotEmpty) {
    final usable = entries.where((e) => e.enabled && !skip.contains(e.id));
    final chosen = <ProxyEntry>[];
    final primary = entries.where((e) => e.id == id && e.enabled).toList();
    if (primary.isNotEmpty && !skip.contains(id)) chosen.add(primary.first);
    if (failover || id == 'auto') {
      // Proxy yang sudah ditandai mati tidak dicoba sebagai cadangan.
      // Pilihan utama tetap dicoba: pilihan pengguna tidak diganti diam-diam.
      chosen.addAll(usable.where((e) => e.id != id && !e.dead));
    }
    return ProxyPlan(true, chosen.map(fromEntry).toList());
  }

  final legacy = profile.proxy.trim();
  if (legacy.isEmpty) return ProxyPlan.none;
  final parsed = parseProxyText(legacy);
  if (parsed == null) return const ProxyPlan(true, []);
  final rule = ProxyEntry(id: '-', scheme: parsed.scheme, host: parsed.host, port: parsed.port).rule;
  return ProxyPlan(true, [
    ResolvedProxy(
      rule: rule,
      host: parsed.host,
      port: parsed.port,
      credentials: parsed.credentials,
      label: legacy.contains('@') ? '$rule (login)' : rule,
    ),
  ]);
}

class ProxySelection {
  /// Proxy terpilih; null + [blocked]=false berarti memang tanpa proxy.
  final ResolvedProxy? chosen;
  final IpGuardVerdict? verdict;
  final bool blocked;
  final List<String> notes;
  const ProxySelection({
    this.chosen,
    this.verdict,
    this.blocked = false,
    this.notes = const [],
  });
}

/// Mencoba kandidat berurutan memakai [guard] (pengukuran IP lewat proxy).
/// Kandidat pertama yang lolos dipakai; bila semua gagal dan proxy wajib,
/// hasilnya `blocked` — tidak pernah jatuh ke koneksi langsung.
///
/// [guard] dipanggil dengan kandidat (null = tanpa proxy, hanya untuk kunci IP).
/// Dengan [guard] null (Penjaga IP mati) kandidat pertama dipakai tanpa tes.
Future<ProxySelection> selectProxy(
  ProxyPlan plan, {
  Future<IpGuardVerdict> Function(ResolvedProxy? candidate)? guard,
  void Function(ResolvedProxy candidate, IpGuardVerdict verdict)? onResult,
}) async {
  if (plan.candidates.isEmpty) {
    if (plan.required) {
      return const ProxySelection(blocked: true, notes: [
        'Profil meminta proxy, tetapi tidak ada proxy aktif yang bisa dipakai '
            '(dihapus, dimatikan, atau formatnya tidak valid).'
      ]);
    }
    final v = guard == null ? null : await guard(null);
    return ProxySelection(
      verdict: v,
      blocked: v != null && !v.allow,
      notes: v == null || v.allow ? const [] : [v.text],
    );
  }
  if (guard == null) return ProxySelection(chosen: plan.candidates.first);

  final notes = <String>[];
  IpGuardVerdict? last;
  for (final c in plan.candidates) {
    final v = await guard(c);
    onResult?.call(c, v);
    last = v;
    if (v.allow) {
      if (notes.isNotEmpty) {
        notes.add('Pindah ke proxy cadangan: ${c.label}.');
      }
      return ProxySelection(chosen: c, verdict: v, notes: notes);
    }
    notes.add('${c.label}: ${v.text}');
  }
  return ProxySelection(blocked: true, verdict: last, notes: notes);
}
