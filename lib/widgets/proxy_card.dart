import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/identity_profile.dart';
import '../providers/app_state.dart';
import '../services/native_bridge.dart';
import '../services/network_diagnostics.dart';
import '../services/webview_ip_probe.dart';
import '../utils/url_policy.dart';

/// Kartu "IP keluar / Proxy" di layar WRT Web.
///
/// IP yang dilihat situs hanya bisa diubah lewat proxy, jadi kartu ini
/// mengatur proxy profil aktif dan menguji hasilnya: IP tanpa proxy dibanding
/// IP lewat proxy, keduanya diukur lewat WebView (sama seperti halaman web).
class ProxyCard extends StatefulWidget {
  final IdentityProfile profile;

  const ProxyCard({super.key, required this.profile});

  @override
  State<ProxyCard> createState() => _ProxyCardState();
}

class _ProxyCardState extends State<ProxyCard> {
  late final TextEditingController _c =
      TextEditingController(text: widget.profile.proxy);
  String? _error;
  bool _busy = false;
  String? _result;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Proxy dari kolom bila formatnya valid (kosong = tanpa proxy), selain itu null.
  String? _validated() {
    final p = _c.text.trim();
    if (!UrlPolicy.isValidProxy(p)) {
      setState(() => _error = 'Format proxy: host:port atau [IPv6]:port');
      return null;
    }
    setState(() => _error = null);
    return p;
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _save() async {
    final p = _validated();
    if (p == null) return;
    final state = context.read<AppState>();
    await state.saveProfile(widget.profile.copyWith(proxy: p).sanitized());
    _snack(p.isEmpty ? 'Proxy dilepas dari profil' : 'Proxy disimpan di profil');
  }

  Future<IpResult> _trace(String proxy) async {
    try {
      final body = await fetchTraceViaWebView(proxy);
      return parseCloudflareTrace(body);
    } on WebViewProbeException catch (e) {
      return IpResult(error: e.message);
    } catch (e) {
      return IpResult(error: '$e');
    }
  }

  String _fmt(IpResult r) => r.ok
      ? '${r.ip}${r.country == null ? '' : ' (${r.country})'}'
      : 'gagal (${r.error})';

  Future<void> _check() async {
    if (_busy) return;
    final p = _validated();
    if (p == null) return;
    setState(() {
      _busy = true;
      _result = null;
    });
    String text;
    try {
      // Tidak ada WebView halaman yang hidup di layar ini, jadi aman memasang
      // lalu melepas proxy sendiri.
      final direct = await _trace('');
      if (p.isEmpty) {
        text = 'IP tanpa proxy: ${_fmt(direct)}\n'
            'Profil belum memakai proxy, jadi situs melihat IP ini.';
      } else {
        final viaProxy = await _trace(p);
        final b = StringBuffer()
          ..writeln('IP tanpa proxy: ${_fmt(direct)}')
          ..writeln('IP lewat proxy: ${_fmt(viaProxy)}');
        if (!viaProxy.ok) {
          b.write('Proxy tidak bisa dipakai. Cek host:port, atau proxy mati / '
              'butuh login.');
        } else if (direct.ok && sameIp(direct.ip!, viaProxy.ip!)) {
          b.write('IP sama: proxy tidak mengubah IP yang dilihat situs.');
        } else {
          b.write('IP berubah: situs melihat IP proxy.');
        }
        text = b.toString();
      }
    } finally {
      if (_c.text.trim().isNotEmpty) {
        try {
          await NativeBridge.clearWebProxy();
        } catch (_) {}
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = text;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.dns_outlined, size: 20),
                const SizedBox(width: 8),
                Text('IP keluar / Proxy', style: theme.textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Untuk profil "${widget.profile.name}". IP yang dilihat situs hanya '
              'bisa diubah lewat proxy; IP tidak bisa diketik bebas.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _c,
              enabled: !_busy,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: 'Proxy (host:port)',
                hintText: 'contoh: 127.0.0.1:8080',
                helperText: 'Kosong = tanpa proxy. HTTP didukung; SOCKS tidak dijamin.',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : _save,
                    child: const Text('Simpan'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _check,
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.travel_explore),
                    label: Text(_busy ? 'Mengecek…' : 'Cek IP'),
                  ),
                ),
              ],
            ),
            if (_result != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SelectableText(_result!, style: theme.textTheme.bodySmall),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
