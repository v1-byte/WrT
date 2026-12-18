import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../services/app_log.dart';
import '../services/code_proposal.dart' show readCodeLog;
import '../services/network_diagnostics.dart';
import '../services/session_history.dart';

const _areaLabels = {
  'aplikasi': 'Aplikasi',
  'agen': 'Agen',
  'proxy': 'Proxy',
  'lokasi': 'Lokasi',
  'profil': 'Profil',
  'sesi': 'Sesi',
  'halaman': 'Halaman',
  'kode': 'Kode',
  'shell': 'Shell',
};

/// Satu layar untuk semua aktivitas: log aplikasi, sesi, galat halaman, dan
/// riwayat kode/shell. Setiap galat menyebut cara memperbaikinya.
class LogScreen extends StatefulWidget {
  const LogScreen({super.key});
  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  static final _fmt = DateFormat('dd MMM HH:mm:ss');
  List<AppLogEntry> _items = [];
  bool _loading = true;
  String _area = '';
  bool _errorsOnly = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  AppLogEntry _sessionEntry(SessionRecord s) {
    final score = s.score;
    final parts = [
      sessionKindLabel(s.kind),
      if (s.exitIp != null) 'IP ${s.exitIp}',
      if (s.country != null) s.country!,
      if (score != null) 'skor $score (${s.grade ?? '-'})',
      if (s.note != null) s.note!,
    ];
    final warn = score != null && score < 60;
    return AppLogEntry(
      s.startedAt,
      warn ? AppLogLevel.warn : AppLogLevel.info,
      'sesi',
      parts.join(' · '),
      hint: warn
          ? 'Buka Cek keamanan untuk melihat temuan dan tombol Perbaiki.'
          : null,
    );
  }

  AppLogEntry _webEntry(WebViewErrorEntry e) {
    final url = WebViewErrorLog.sanitizeUrl(e.url);
    return AppLogEntry(
      e.time,
      AppLogLevel.error,
      'halaman',
      '${e.mainFrame ? 'Halaman utama' : 'Resource'} $url → ${e.description} (${e.code})',
      hint: fixHintFor(e.description) ??
          'Periksa koneksi, alamat situs, dan proxy di Manajer Proxy, lalu muat ulang halaman.',
    );
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    final codeLog = await readCodeLog();
    final items = <AppLogEntry>[
      ...await AppLog.load(),
      for (final s in app.sessions) _sessionEntry(s),
      ...codeLog.map(parseCodeLogEntry).whereType<AppLogEntry>(),
      for (final e in WebViewErrorLog.instance.entries) _webEntry(e),
    ]..sort((a, b) => b.at.compareTo(a.at));
    if (mounted) {
      setState(() {
        _items = items;
        _loading = false;
      });
    }
  }

  List<AppLogEntry> get _visible => [
        for (final e in _items)
          if ((_area.isEmpty || e.area == _area) &&
              (!_errorsOnly || e.level != AppLogLevel.info))
            e,
      ];

  String _line(AppLogEntry e) {
    final tag = switch (e.level) {
      AppLogLevel.error => 'GALAT',
      AppLogLevel.warn => 'PERINGATAN',
      AppLogLevel.info => 'INFO',
    };
    final b = StringBuffer(
        '${_fmt.format(e.at)} [$tag] ${_areaLabels[e.area] ?? e.area}: ${e.message}');
    if (e.hint != null) b.write('\n  Cara memperbaiki: ${e.hint}');
    return b.toString();
  }

  Future<void> _copy() async {
    final text = _visible.map(_line).join('\n');
    await Clipboard.setData(
        ClipboardData(text: text.isEmpty ? 'Log kosong.' : text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
          SnackBar(content: Text('${_visible.length} entri disalin.')));
  }

  Future<void> _clearAppLog() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Hapus log aplikasi?'),
        content: const Text(
            'Hanya catatan aktivitas aplikasi yang dihapus. Riwayat sesi, riwayat kode, '
            'dan galat halaman tidak ikut terhapus.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Hapus')),
        ],
      ),
    );
    if (ok != true) return;
    await AppLog.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final visible = _visible;
    final areas = {for (final e in _items) e.area}.toList()
      ..sort((a, b) => (_areaLabels[a] ?? a).compareTo(_areaLabels[b] ?? b));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Log aktivitas'),
        actions: [
          IconButton(
            tooltip: 'Salin yang tampil',
            icon: const Icon(Icons.copy_outlined),
            onPressed: visible.isEmpty ? null : _copy,
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'clear') _clearAppLog();
              if (v == 'reload') _load();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'reload', child: Text('Muat ulang')),
              PopupMenuItem(value: 'clear', child: Text('Hapus log aplikasi')),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                SizedBox(
                  height: 52,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    children: [
                      for (final a in ['', ...areas])
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: ChoiceChip(
                            label: Text(
                                a.isEmpty ? 'Semua' : (_areaLabels[a] ?? a)),
                            selected: _area == a,
                            onSelected: (_) => setState(() => _area = a),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FilterChip(
                          avatar: Icon(Icons.error_outline,
                              size: 18,
                              color: _errorsOnly ? scheme.error : null),
                          label: const Text('Hanya galat & peringatan'),
                          selected: _errorsOnly,
                          onSelected: (v) => setState(() => _errorsOnly = v),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('${visible.length} dari ${_items.length} entri',
                        style: theme.textTheme.bodySmall),
                  ),
                ),
                Expanded(
                  child: visible.isEmpty
                      ? const Center(
                          child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('Belum ada aktivitas yang cocok.',
                              textAlign: TextAlign.center),
                        ))
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                            itemCount: visible.length,
                            itemBuilder: (context, i) =>
                                _tile(context, visible[i]),
                          ),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _tile(BuildContext context, AppLogEntry e) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = switch (e.level) {
      AppLogLevel.error => scheme.error,
      AppLogLevel.warn => Colors.amber.shade800,
      AppLogLevel.info => scheme.onSurfaceVariant,
    };
    final icon = switch (e.level) {
      AppLogLevel.error => Icons.error_outline,
      AppLogLevel.warn => Icons.warning_amber_outlined,
      AppLogLevel.info => Icons.info_outline,
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onLongPress: () async {
          await Clipboard.setData(ClipboardData(text: _line(e)));
          if (context.mounted) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(const SnackBar(content: Text('Entri disalin.')));
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(e.message, style: theme.textTheme.bodyMedium)),
              ]),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(left: 28),
                child: Text(
                  '${_fmt.format(e.at)} · ${_areaLabels[e.area] ?? e.area}',
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              if (e.hint != null) ...[
                const SizedBox(height: 8),
                Container(
                  margin: const EdgeInsets.only(left: 28),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.lightbulb_outline,
                            size: 18, color: scheme.onPrimaryContainer),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(e.hint!,
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: scheme.onPrimaryContainer)),
                        ),
                      ]),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
