import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../services/leak_check.dart' show LeakStatus, leakStatusLabel;
import '../services/session_export.dart';
import '../services/session_history.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/empty_state.dart';
import '../widgets/spring_switch.dart';

/// Riwayat sesi lokal: IP (disamarkan), lokasi (dibulatkan), dan hasil
/// pemeriksaan per sesi. Bisa diekspor (JSON / CSV) tanpa data sensitif.
class SessionHistoryScreen extends StatefulWidget {
  const SessionHistoryScreen({super.key});

  @override
  State<SessionHistoryScreen> createState() => _SessionHistoryScreenState();
}

class _SessionHistoryScreenState extends State<SessionHistoryScreen> {
  @override
  void initState() {
    super.initState();
    context.read<AppState>().closeStaleMockSessions();
  }

  Future<void> _confirmClear(AppState app) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Hapus semua riwayat sesi?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Hapus')),
        ],
      ),
    );
    if (ok == true) await app.clearSessions();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final list = app.sessions;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Riwayat sesi'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Menu riwayat',
            onSelected: (v) async {
              switch (v) {
                case 'json':
                  await shareSessions(list, csv: false);
                case 'csv':
                  await shareSessions(list, csv: true);
                case 'clear':
                  await _confirmClear(app);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'json', enabled: list.isNotEmpty, child: const Text('Ekspor JSON')),
              PopupMenuItem(value: 'csv', enabled: list.isNotEmpty, child: const Text('Ekspor CSV')),
              PopupMenuItem(value: 'clear', enabled: list.isNotEmpty, child: const Text('Hapus semua')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: ContentWidth(
          child: ListView(
            padding: const EdgeInsets.all(AppSpace.m),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SpringSwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Catat sesi'),
                      subtitle: const Text('Disimpan hanya di perangkat ini.'),
                      value: app.sessionLogEnabled,
                      onChanged: app.setSessionLogEnabled,
                    ),
                    Text(
                      'Yang dicatat: IP keluar disamarkan (203.0.113.x), negara, lokasi '
                      'dibulatkan ±1 km, skema proxy, dan hasil pemeriksaan. Tidak '
                      'dicatat: URL, host atau login proxy, nama perangkat, email.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.m),
              if (list.isEmpty)
                const SizedBox(
                  height: 320,
                  child: EmptyState(
                    icon: Icons.history_toggle_off,
                    title: 'Belum ada sesi',
                    subtitle: 'Sesi WRT Web, lokasi tiruan, dan Skor kebocoran akan muncul di sini.',
                  ),
                )
              else
                for (final r in list) ...[
                  _SessionTile(record: r, onDelete: () => app.removeSession(r.id)),
                  const SizedBox(height: AppSpace.s),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  final SessionRecord record;
  final VoidCallback onDelete;
  const _SessionTile({required this.record, required this.onDelete});

  static final _fmt = DateFormat('dd MMM yyyy · HH:mm');

  IconData get _icon => switch (record.kind) {
        SessionKind.web => Icons.language,
        SessionKind.mock => Icons.my_location,
        SessionKind.check => Icons.radar,
      };

  String _duration(Duration? d) {
    if (d == null) return 'berjalan / tidak tercatat selesai';
    if (d.inSeconds < 60) return '${d.inSeconds} dtk';
    if (d.inMinutes < 60) return '${d.inMinutes} mnt';
    return '${d.inHours} j ${d.inMinutes % 60} mnt';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = record;
    final lines = <String>[
      if (r.exitIp != null) 'IP ${r.exitIp}${r.country == null ? '' : ' (${r.country})'}',
      if (r.lat != null && r.lng != null)
        'Lokasi ≈ ${r.lat!.toStringAsFixed(2)}, ${r.lng!.toStringAsFixed(2)}',
      r.proxyUsed ? 'Proxy ${r.proxyScheme ?? ''}'.trim() : 'Tanpa proxy',
      if (r.kind != SessionKind.check) 'Durasi ${_duration(r.duration)}',
      if (r.note != null) r.note!,
    ];
    return Semantics(
      container: true,
      label: '${sessionKindLabel(r.kind)}, ${_fmt.format(r.startedAt)}. ${lines.join('. ')}'
          '${r.score == null ? '' : '. Skor ${r.score} nilai ${r.grade}'}',
      child: ExcludeSemantics(
        child: AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(_icon),
                  const SizedBox(width: AppSpace.m),
                  Expanded(
                    child: Text(sessionKindLabel(r.kind), style: theme.textTheme.titleSmall),
                  ),
                  if (r.score != null)
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpace.s),
                      child: Text(
                        '${r.score} · ${r.grade}',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: gradeColor(context, r.grade ?? 'E'),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  Semantics(
                    button: true,
                    label: 'Hapus sesi ini',
                    child: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Hapus',
                      onPressed: onDelete,
                    ),
                  ),
                ],
              ),
              Text(_fmt.format(r.startedAt),
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: AppSpace.xs),
              for (final l in lines) Text(l),
              if (r.checks.isNotEmpty) ...[
                const SizedBox(height: AppSpace.s),
                Wrap(
                  spacing: AppSpace.s,
                  runSpacing: AppSpace.xs,
                  children: [
                    for (final e in r.checks.entries)
                      _CheckChip(id: e.key, status: e.value),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckChip extends StatelessWidget {
  final String id;
  final String status;
  const _CheckChip({required this.id, required this.status});

  @override
  Widget build(BuildContext context) {
    final s = LeakStatus.values.firstWhere((e) => e.name == status, orElse: () => LeakStatus.unknown);
    final color = leakStatusColor(context, s);
    return Chip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(leakStatusIcon(s), size: 16, color: color),
      label: Text('$id: ${leakStatusLabel(s)}'),
    );
  }
}
