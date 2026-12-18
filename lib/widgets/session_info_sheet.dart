import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/session_info.dart';

/// Panel "Info sesi": (1) ID dan identitas dari URL, (2) identitas browser
/// dan perangkat yang mungkin terbaca. Nilai token disamarkan secara bawaan.
class SessionInfoSheet extends StatefulWidget {
  final String url;
  final String profileName;
  final List<UrlIdentifier> urlIds;
  final List<IdentityRow> rows;

  /// Catatan di atas panel (mis. JavaScript mati sehingga nilai belum dibaca).
  final String? note;

  /// Dipanggil setelah panel ditutup bila tombol hapus ditekan.
  final Future<void> Function()? onClear;

  const SessionInfoSheet({
    super.key,
    required this.url,
    required this.profileName,
    required this.urlIds,
    required this.rows,
    this.note,
    this.onClear,
  });

  static Future<void> show(
    BuildContext context, {
    required String url,
    required String profileName,
    required List<UrlIdentifier> urlIds,
    required List<IdentityRow> rows,
    String? note,
    Future<void> Function()? onClear,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => SessionInfoSheet(
        url: url,
        profileName: profileName,
        urlIds: urlIds,
        rows: rows,
        note: note,
        onClear: onClear,
      ),
    );
  }

  @override
  State<SessionInfoSheet> createState() => _SessionInfoSheetState();
}

class _SessionInfoSheetState extends State<SessionInfoSheet> {
  /// Indeks parameter URL yang nilainya sedang ditampilkan penuh.
  final Set<int> _revealed = {};

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _copy(String text, String done) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _snack(done);
  }

  Color _statusColor(ThemeData t, ExposureStatus s) {
    final c = t.colorScheme;
    switch (s) {
      case ExposureStatus.readable:
        return c.errorContainer;
      case ExposureStatus.possible:
        return c.tertiaryContainer;
      case ExposureStatus.notReadable:
        return c.primaryContainer;
      case ExposureStatus.serverOnly:
        return c.surfaceContainerHighest;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final host = SessionInfo.stripQuery(widget.url);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) {
        return ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Info sesi', style: theme.textTheme.titleLarge),
                ),
                IconButton(
                  tooltip: 'Salin laporan (token disamarkan)',
                  icon: const Icon(Icons.copy_all_outlined),
                  onPressed: () => _copy(
                    SessionInfo.formatReport(
                      url: widget.url,
                      urlIds: widget.urlIds,
                      rows: widget.rows,
                      profileName: widget.profileName,
                    ),
                    'Laporan disalin (token disamarkan)',
                  ),
                ),
              ],
            ),
            Text(
              '${widget.profileName}${host.isEmpty ? '' : ' · $host'}',
              style: muted,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (widget.note != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(widget.note!, style: theme.textTheme.bodySmall),
              ),
            ],
            const SizedBox(height: 16),
            Text('1. ID dan identitas dari URL',
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            for (var i = 0; i < widget.urlIds.length; i++)
              _urlTile(theme, i, widget.urlIds[i], muted),
            const SizedBox(height: 4),
            Text(SessionInfo.urlCaveat, style: muted),
            const SizedBox(height: 20),
            Text('2. Identitas browser dan perangkat yang mungkin terbaca',
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final r in widget.rows) _identityTile(theme, r, muted),
            if (widget.onClear != null) ...[
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.cleaning_services_outlined),
                label: const Text('Hapus cookie, cache & storage'),
                onPressed: () {
                  final fn = widget.onClear!;
                  Navigator.pop(context);
                  fn();
                },
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _urlTile(ThemeData theme, int i, UrlIdentifier e, TextStyle? muted) {
    final shown = e.present
        ? (_revealed.contains(i) ? e.value! : SessionInfo.maskToken(e.value!))
        : 'tidak ada di URL';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.name,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFamily: 'monospace',
                    color: e.present ? null : theme.colorScheme.outline,
                  ),
                ),
                Text(e.meaning, style: muted),
                const SizedBox(height: 2),
                e.present
                    ? SelectableText(
                        shown,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontFamily: 'monospace'),
                      )
                    : Text(shown,
                        style: muted?.copyWith(fontStyle: FontStyle.italic)),
              ],
            ),
          ),
          if (e.present) ...[
            IconButton(
              tooltip: _revealed.contains(i) ? 'Samarkan nilai' : 'Tampilkan nilai',
              icon: Icon(_revealed.contains(i)
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined),
              onPressed: () => setState(() {
                if (!_revealed.remove(i)) _revealed.add(i);
              }),
            ),
            IconButton(
              tooltip: 'Salin nilai',
              icon: const Icon(Icons.copy),
              onPressed: () => _copy(e.value!, 'Nilai ${e.name} disalin'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _identityTile(ThemeData theme, IdentityRow r, TextStyle? muted) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(r.label, style: theme.textTheme.titleSmall),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: _statusColor(theme, r.status),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child:
                      Text(r.status.label, style: theme.textTheme.labelSmall),
                ),
              ],
            ),
            Text('Sumber: ${r.source}', style: muted),
            const SizedBox(height: 4),
            SelectableText(r.value, style: theme.textTheme.bodyMedium),
            if (r.note != null) ...[
              const SizedBox(height: 4),
              Text(r.note!, style: muted),
            ],
          ],
        ),
      ),
    );
  }
}
