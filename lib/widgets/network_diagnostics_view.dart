import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../providers/app_state.dart';
import '../screens/webview_screen.dart';
import '../services/ai_provider.dart';
import '../services/native_bridge.dart';
import '../services/network_diagnostics.dart';

/// Isi tab "Diagnosa jaringan" di panel Kopilot: temuan + tombol perbaikan,
/// detail latensi/IP, dan log galat WebView.
class NetworkDiagnosticsView extends StatefulWidget {
  /// Kirim ringkasan (IP disamarkan) ke obrolan Kopilot. null = tombol disembunyikan
  /// (mis. API key belum diisi).
  final void Function(String message)? onAskCopilot;

  const NetworkDiagnosticsView({super.key, this.onAskCopilot});

  @override
  State<NetworkDiagnosticsView> createState() => _NetworkDiagnosticsViewState();
}

class _NetworkDiagnosticsViewState extends State<NetworkDiagnosticsView> {
  String? _notice;

  void _say(String msg) {
    if (mounted) setState(() => _notice = msg);
  }

  // ---- Tombol perbaikan ----

  Future<void> _fix(FixAction a, AppState state) async {
    switch (a) {
      case FixAction.openNetworkSettings:
        try {
          await NativeBridge.openNetworkSettings();
        } catch (_) {
          _say('Tidak bisa membuka pengaturan jaringan di perangkat ini.');
        }
      case FixAction.clearProxy:
        await _clearProxy(state);
      case FixAction.clearWebData:
        await _clearWebData();
      case FixAction.openIpInWebView:
        _openIpInWebView(state);
      case FixAction.clearErrorLog:
        WebViewErrorLog.instance.clear();
        _say('Log galat WebView dihapus.');
      case FixAction.rerun:
        await state.diagnostics.run(
          proxy: state.activeProfile?.proxy ?? '',
          aiHost: state.aiEndpointHost,
          aiProviderLabel: state.aiProvider.label,
        );
    }
  }

  Future<bool> _confirm(String title, String body, String okLabel) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(okLabel),
          ),
        ],
      ),
    );
    return ok == true && mounted;
  }

  Future<void> _clearProxy(AppState state) async {
    final p = state.activeProfile;
    if (p == null || p.proxy.trim().isEmpty) {
      _say('Profil aktif tidak memakai proxy.');
      return;
    }
    final go = await _confirm(
      'Lepas proxy profil?',
      'Proxy "${p.proxy}" dihapus dari profil "${p.name}". Halaman berikutnya '
          'dimuat tanpa proxy dan memakai IP asli perangkat.',
      'Lepas proxy',
    );
    if (!go) return;
    await state.saveProfile(p.copyWith(proxy: ''));
    await NativeBridge.clearWebProxy();
    _say('Proxy dilepas dari profil "${p.name}". Muat ulang halaman di WRT Web.');
  }

  Future<void> _clearWebData() async {
    final go = await _confirm(
      'Hapus data WebView?',
      'Cookie, cache, dan penyimpanan lokal WebView dihapus. Anda akan keluar '
          'dari situs yang sedang login di WRT Web.',
      'Hapus',
    );
    if (!go) return;
    try {
      await CookieManager.instance().deleteAllCookies();
      await InAppWebViewController.clearAllCache();
      await WebStorageManager.instance().deleteAllData();
      _say('Cookie, cache, dan penyimpanan lokal WebView dibersihkan.');
    } catch (e) {
      _say('Gagal membersihkan data WebView: $e');
    }
  }

  void _openIpInWebView(AppState state) {
    final profile = state.activeProfile;
    if (profile == null) {
      _say('Belum ada profil aktif untuk membuka WebView.');
      return;
    }
    final nav = Navigator.of(context);
    nav.pop(); // tutup panel Kopilot
    nav.push(
      MaterialPageRoute(
        builder: (_) => WebViewScreen(
          url: 'https://www.cloudflare.com/cdn-cgi/trace',
          profile: profile,
        ),
      ),
    );
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    _say('Laporan disalin ke papan klip.');
  }

  // ---- UI ----

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final diag = state.diagnostics;
    final log = WebViewErrorLog.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([diag, log]),
      builder: (context, _) {
        final theme = Theme.of(context);
        final report = diag.report;
        final proxy = state.activeProfile?.proxy ?? '';
        final errors = log.entries;
        final findings = report == null
            ? const <Finding>[]
            : analyzeDiagnostics(
                report: report,
                errors: errors,
                proxy: proxy,
                previous: diag.history.skip(1).toList(),
              );

        String reportText({required bool forAi}) => buildDiagnosticsReport(
              report: report!,
              errors: errors,
              proxy: proxy,
              findings: findings,
              forAi: forAi,
            );

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: diag.running
                        ? null
                        : () => diag.run(
                              proxy: proxy,
                              aiHost: state.aiEndpointHost,
                              aiProviderLabel: state.aiProvider.label,
                            ),
                    icon: const Icon(Icons.network_check),
                    label: Text(report == null ? 'Jalankan diagnosa' : 'Ulangi diagnosa'),
                  ),
                ),
                if (report != null)
                  PopupMenuButton<String>(
                    tooltip: 'Lainnya',
                    onSelected: (v) {
                      if (v == 'copy') {
                        _copy(reportText(forAi: false));
                      } else if (widget.onAskCopilot != null) {
                        widget.onAskCopilot!(
                          'Ini hasil diagnosa jaringan di app WRT (IP sudah disamarkan). '
                              'Jelaskan masalah utamanya dan langkah perbaikan, singkat:\n\n'
                              '${reportText(forAi: true)}',
                        );
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'copy', child: Text('Salin laporan')),
                      if (widget.onAskCopilot != null)
                        const PopupMenuItem(value: 'ask', child: Text('Tanya Kopilot')),
                    ],
                  ),
              ],
            ),
            if (diag.running) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              Text(diag.stage, style: theme.textTheme.bodySmall),
            ],
            if (diag.runError != null) ...[
              const SizedBox(height: 12),
              Text(diag.runError!,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.error)),
            ],
            if (_notice != null) ...[
              const SizedBox(height: 12),
              Card(
                color: theme.colorScheme.secondaryContainer,
                margin: EdgeInsets.zero,
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.info_outline),
                  title: Text(_notice!),
                  trailing: IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: 'Tutup',
                    onPressed: () => setState(() => _notice = null),
                  ),
                ),
              ),
            ],
            if (report == null && !diag.running) ...[
              const SizedBox(height: 16),
              Text(
                'Mengukur status jaringan, latensi (DNS + sambung + respons pertama) '
                'dan IP publik perangkat, lalu menyarankan perbaikan dari hasilnya '
                'dan dari log galat WebView.',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              Text(
                'Uji ini menghubungi gstatic.com, cloudflare.com, dan ${state.aiEndpointHost} '
                '(dan api.ipify.org bila Cloudflare gagal). Koneksinya langsung dari '
                'app, tidak lewat proxy WebView. Bila profil memakai proxy, IP juga '
                'diukur lewat WebView (tanpa tampilan) dan dibandingkan dengan IP '
                'perangkat untuk mendeteksi kebocoran proxy.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
            if (report != null) ...[
              const SizedBox(height: 16),
              _SectionTitle('Temuan'),
              for (final x in findings)
                _FindingCard(
                  finding: x,
                  busy: diag.running,
                  onAction: (a) => _fix(a, state),
                ),
              const SizedBox(height: 8),
              _SectionTitle('Jaringan & WebView'),
              _Kv('Koneksi', _netText(report.net)),
              _Kv('WebView',
                  '${report.webView.package ?? '?'} ${report.webView.version ?? ''}'.trim()),
              _Kv(
                'Proxy WebView',
                report.webView.proxySupported == null
                    ? '?'
                    : (report.webView.proxySupported! ? 'didukung' : 'tidak didukung'),
              ),
              _Kv('Proxy profil aktif', proxy.trim().isEmpty ? 'tidak ada' : proxy.trim()),
              const SizedBox(height: 8),
              _SectionTitle('Latensi'),
              for (final r in report.latency) _LatencyRow(r),
              if (report.proxyTcp != null) _LatencyRow(report.proxyTcp!),
              if (diag.history.length > 1)
                _Kv(
                  'Riwayat',
                  'median terburuk, terbaru dulu: ${diag.history.map((h) => h.worstMedianMs == null ? '—' : '${h.worstMedianMs}').join(' · ')} ms',
                ),
              const SizedBox(height: 8),
              _SectionTitle('IP publik perangkat'),
              if (report.ip.ok) ...[
                _Kv('IP', report.ip.ip!, selectable: true),
                if (report.ip.country != null) _Kv('Negara', report.ip.country!),
                if (report.ip.colo != null) _Kv('Titik Cloudflare', report.ip.colo!),
                _Kv('Sumber', report.ip.source ?? '—'),
              ] else
                _Kv('IP', 'gagal dicek (${report.ip.error ?? 'galat'})'),
              if (report.webViewIp != null) ...[
                const SizedBox(height: 8),
                _SectionTitle('IP lewat WebView (proxy)'),
                if (report.webViewIp!.ok) ...[
                  _Kv('IP', report.webViewIp!.ip!, selectable: true),
                  if (report.webViewIp!.country != null)
                    _Kv('Negara', report.webViewIp!.country!),
                ] else
                  _Kv(
                    'IP',
                    'gagal (${report.webViewIp!.error ?? 'galat'})',
                    valueColor: theme.colorScheme.error,
                  ),
              ],
            ],
            const SizedBox(height: 8),
            _ErrorLogSection(
              entries: errors,
              onClear: () => _fix(FixAction.clearErrorLog, state),
            ),
          ],
        );
      },
    );
  }

  static String _netText(Map<String, dynamic> n) {
    final label = n['label']?.toString() ?? '—';
    final ok = n['online'] == true ? 'tervalidasi' : 'belum tervalidasi';
    final down = n['downKbps'];
    final bw = (down is int && down > 0)
        ? ' · ~${(down / 1000).toStringAsFixed(0)} Mbps↓'
        : '';
    return '$label · $ok$bw';
  }
}

// ---------------------------------------------------------------------------

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );
}

class _Kv extends StatelessWidget {
  final String k;
  final String v;
  final bool selectable;
  final Color? valueColor;
  const _Kv(this.k, this.v, {this.selectable = false, this.valueColor});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final valueStyle = theme.textTheme.bodyMedium?.copyWith(color: valueColor);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(k,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
          Expanded(
            child: selectable
                ? SelectableText(v, style: valueStyle)
                : Text(v, style: valueStyle),
          ),
        ],
      ),
    );
  }
}

class _LatencyRow extends StatelessWidget {
  final LatencyResult r;
  const _LatencyRow(this.r);

  @override
  Widget build(BuildContext context) {
    final value = r.reachable
        ? '${r.medianMs} ms (${r.minMs}–${r.maxMs}) · jitter ${r.jitterMs ?? '-'} ms · '
            '${r.dnsMs == null ? '' : 'DNS ${r.dnsMs} ms · '}'
            '${r.samples.length}/${r.attempts}'
        : 'gagal — ${r.error ?? 'tidak diketahui'}';
    return _Kv(
      r.label,
      value,
      valueColor: r.reachable ? null : Theme.of(context).colorScheme.error,
    );
  }
}

class _FindingCard extends StatelessWidget {
  final Finding finding;
  final bool busy;
  final void Function(FixAction) onAction;
  const _FindingCard({
    required this.finding,
    required this.busy,
    required this.onAction,
  });

  static (IconData, Color) _look(Severity s, ColorScheme c) {
    switch (s) {
      case Severity.error:
        return (Icons.error_outline, c.error);
      case Severity.warn:
        return (Icons.warning_amber_rounded, Colors.orange);
      case Severity.info:
        return (Icons.info_outline, c.primary);
      case Severity.ok:
        return (Icons.check_circle_outline, Colors.green);
    }
  }

  static (IconData, String) _btn(FixAction a) {
    switch (a) {
      case FixAction.openNetworkSettings:
        return (Icons.settings_ethernet, 'Pengaturan jaringan');
      case FixAction.clearProxy:
        return (Icons.link_off, 'Lepas proxy');
      case FixAction.clearWebData:
        return (Icons.cleaning_services_outlined, 'Hapus cookie & cache');
      case FixAction.openIpInWebView:
        return (Icons.public, 'Cek IP di WebView');
      case FixAction.clearErrorLog:
        return (Icons.delete_outline, 'Hapus log galat');
      case FixAction.rerun:
        return (Icons.refresh, 'Uji ulang');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, color) = _look(finding.severity, theme.colorScheme);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: color, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(finding.title, style: theme.textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        finding.detail,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (finding.actions.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final a in finding.actions)
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: busy ? null : () => onAction(a),
                      icon: Icon(_btn(a).$1, size: 18),
                      label: Text(_btn(a).$2),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ErrorLogSection extends StatelessWidget {
  final List<WebViewErrorEntry> entries;
  final VoidCallback onClear;
  const _ErrorLogSection({required this.entries, required this.onClear});

  static String _hms(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        leading: const Icon(Icons.bug_report_outlined),
        title: Text('Log galat WebView (${entries.length})'),
        subtitle: const Text('Sejak app dibuka · hanya di memori'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          if (entries.isEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Belum ada galat. Buka halaman di WRT Web; galat muat akan tercatat di sini.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            )
          else ...[
            for (final e in entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_hms(e.time)} · ${e.mainFrame ? 'HALAMAN' : 'sub-resource'} · '
                      '${e.description} (${e.code}${e.type != null ? ', ${e.type}' : ''})',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: e.mainFrame ? theme.colorScheme.error : null,
                      ),
                    ),
                    Text(
                      e.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onClear,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Hapus log'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
