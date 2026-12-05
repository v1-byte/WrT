import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/proxy_entry.dart';
import '../providers/app_state.dart';
import '../services/native_bridge.dart';
import '../services/proxy_health.dart';
import '../services/proxy_resolver.dart';

/// Manajer proxy: daftar berurutan (urutan = prioritas cadangan), login
/// user:pass, SOCKS5, tes latensi/kesehatan. Kata sandi hanya di penyimpanan
/// terenkripsi dan tidak pernah tampil lagi setelah disimpan.
class ProxyManagerScreen extends StatefulWidget {
  const ProxyManagerScreen({super.key});

  @override
  State<ProxyManagerScreen> createState() => _ProxyManagerScreenState();
}

class _ProxyManagerScreenState extends State<ProxyManagerScreen> {
  final Set<String> _busy = {};

  Future<void> _test(ProxyEntry e, {String? directIp}) async {
    final state = context.read<AppState>();
    setState(() => _busy.add(e.id));
    try {
      final creds = e.hasAuth ? await state.proxyStore.credentials(e.id) : null;
      final r = await testResolvedProxy(
        ResolvedProxy(
          rule: e.rule, host: e.host, port: e.port,
          credentials: creds, entryId: e.id, label: e.label,
        ),
        directIp: directIp ?? await measureDirectIp(),
      );
      await state.recordProxyHealth(
        e.id, ok: r.ok, tcpMs: r.tcpMs, traceMs: r.traceMs,
        ip: r.ip, country: r.country, error: r.error,
      );
    } finally {
      // Tes mengubah proxy WebView global; lepas agar tidak membekas.
      await NativeBridge.clearWebProxy();
      if (mounted) setState(() => _busy.remove(e.id));
    }
  }

  Future<void> _testAll() async {
    final state = context.read<AppState>();
    final direct = await measureDirectIp();
    for (final e in List.of(state.proxies.where((e) => e.enabled))) {
      if (!mounted) return;
      await _test(e, directIp: direct);
    }
  }

  Future<void> _edit([ProxyEntry? e]) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ProxyForm(entry: e),
    );
  }

  Future<void> _confirmRemove(ProxyEntry e) async {
    final state = context.read<AppState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus proxy ini?'),
        content: Text('"${e.label}" akan dihapus dari daftar.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok == true) await state.removeProxyEntry(e.id);
  }

  Color _dot(ProxyEntry e, ColorScheme cs) => e.healthy == null
      ? cs.outline
      : (e.healthy! ? Colors.green : cs.error);

  String _status(ProxyEntry e) {
    if (e.healthy == null) return 'Belum dites';
    if (!e.healthy!) return 'Gagal: ${e.lastError ?? 'tidak diketahui'}';
    final b = StringBuffer('Sehat');
    if (e.tcpMs != null) b.write(' · TCP ${e.tcpMs} ms');
    if (e.traceMs != null) b.write(' · muat ${e.traceMs} ms');
    if (e.exitIp != null) {
      b.write('\nIP keluar ${e.exitIp}${e.exitCountry == null ? '' : ' (${e.exitCountry})'}');
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daftar proxy'),
        actions: [
          IconButton(
            tooltip: 'Tes semua proxy (apakah berfungsi)',
            icon: const Icon(Icons.speed),
            onPressed: _busy.isNotEmpty || state.proxies.isEmpty ? null : _testAll,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        tooltip: 'Tambah proxy baru',
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('Tambah proxy'),
      ),
      body: Column(
        children: [
          SwitchListTile(
            title: const Text('Pindah otomatis ke proxy cadangan'),
            subtitle: const Text(
              'Bila proxy pilihan gagal, coba proxy aktif berikutnya sesuai '
              'urutan. Tidak pernah jatuh ke koneksi langsung: tanpa proxy '
              'yang hidup, halaman diblokir.',
            ),
            value: state.proxyFailover,
            onChanged: state.setProxyFailover,
          ),
          const Divider(height: 1),
          Expanded(
            child: state.proxies.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Belum ada proxy. Tekan tombol "Tambah proxy" di bawah '
                          '(jenis http, https, atau socks5; boleh memakai nama pengguna dan sandi).',
                          textAlign: TextAlign.center),
                    ),
                  )
                : ReorderableListView.builder(
                    buildDefaultDragHandles: true,
                    itemCount: state.proxies.length,
                    onReorder: state.reorderProxies,
                    itemBuilder: (ctx, i) {
                      final e = state.proxies[i];
                      final busy = _busy.contains(e.id);
                      return ListTile(
                        key: ValueKey(e.id),
                        leading: busy
                            ? const SizedBox(
                                width: 18, height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : Icon(Icons.circle, size: 14, color: _dot(e, cs)),
                        title: Text(
                          '${i + 1}. ${e.label}'
                          '${e.hasAuth ? '  🔒' : ''}',
                        ),
                        subtitle: Text(
                          '${e.scheme.name}://${e.host}:${e.port}\n${_status(e)}',
                          style: TextStyle(
                            color: e.healthy == false ? cs.error : null,
                          ),
                        ),
                        isThreeLine: true,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Switch(
                              value: e.enabled,
                              onChanged: (v) => state.setProxyEnabled(e.id, v),
                            ),
                            PopupMenuButton<String>(
                              tooltip: 'Pilihan untuk proxy ini',
                              onSelected: (v) async {
                                if (v == 'test') _test(e);
                                if (v == 'edit') _edit(e);
                                if (v == 'del') await _confirmRemove(e);
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'test', child: Text('Tes apakah berfungsi')),
                                PopupMenuItem(value: 'edit', child: Text('Ubah')),
                                PopupMenuItem(value: 'del', child: Text('Hapus')),
                              ],
                            ),
                            const SizedBox(width: 24), // ruang pegangan seret
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _ProxyForm extends StatefulWidget {
  final ProxyEntry? entry;
  const _ProxyForm({this.entry});

  @override
  State<_ProxyForm> createState() => _ProxyFormState();
}

class _ProxyFormState extends State<_ProxyForm> {
  late final _name = TextEditingController(text: widget.entry?.name ?? '');
  late final _addr = TextEditingController(
    text: widget.entry == null
        ? ''
        : '${widget.entry!.scheme.name}://${widget.entry!.host}:${widget.entry!.port}',
  );
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _clearAuth = false;
  String? _err;

  @override
  void dispose() {
    _name.dispose();
    _addr.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final parsed = parseProxyText(_addr.text);
    if (parsed == null) {
      setState(() => _err =
          'Format: host:port, skema://host:port, atau user:pass@host:port');
      return;
    }
    ProxyCredentials? creds;
    if (_user.text.trim().isNotEmpty) {
      creds = ProxyCredentials(_user.text.trim(), _pass.text);
    } else if (parsed.credentials != null) {
      creds = parsed.credentials;
    } else if (_clearAuth) {
      creds = const ProxyCredentials('', '');
    }
    final base = widget.entry ??
        ProxyEntry(id: '', host: parsed.host, port: parsed.port);
    await context.read<AppState>().saveProxyEntry(
          base.copyWith(
            name: _name.text.trim(),
            scheme: parsed.scheme,
            host: parsed.host,
            port: parsed.port,
          ),
          creds: creds,
        );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.entry != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(editing ? 'Ubah proxy' : 'Tambah proxy',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                  labelText: 'Nama (opsional)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _addr,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Alamat',
                hintText: 'socks5://host:1080  atau  host:8080',
                errorText: _err,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() => _err = null),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _user,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Pengguna (opsional)',
                helperText: editing && widget.entry!.hasAuth
                    ? 'Login tersimpan. Isi untuk menggantinya.'
                    : null,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pass,
              obscureText: true,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Kata sandi',
                helperText: 'Disimpan terenkripsi di perangkat, tidak diekspor.',
                border: OutlineInputBorder(),
              ),
            ),
            if (editing && widget.entry!.hasAuth)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _clearAuth,
                onChanged: (v) => setState(() => _clearAuth = v ?? false),
                title: const Text('Hapus login tersimpan'),
              ),
            const SizedBox(height: 8),
            FilledButton(onPressed: _save, child: const Text('Simpan')),
          ],
        ),
      ),
    );
  }
}
