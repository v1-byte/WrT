import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/page_editor.dart';
import 'spring_switch.dart';

typedef ProposeEdits = Future<String> Function(String request, String? pageContext);
typedef ApplyEdits = Future<int> Function(PageEditPlan plan);
typedef UndoEdits = Future<int> Function();
typedef PreviewEdits = Future<List<EditPreview>> Function(PageEditPlan plan);

/// Lembar "Edit halaman": hanya untuk situs yang ada di daftar situs milik saya.
/// Alur: tulis permintaan → AI mengusulkan → pratinjau → terapkan → (opsional) batalkan.
Future<void> showPageEditSheet(
  BuildContext context, {
  required String pageUrl,
  required Future<String?> Function() readPage,
  required ProposeEdits propose,
  required ApplyEdits apply,
  required UndoEdits undo,
  PreviewEdits? preview,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _PageEditSheet(
      pageUrl: pageUrl,
      readPage: readPage,
      propose: propose,
      apply: apply,
      undo: undo,
      preview: preview,
    ),
  );
}

class _PageEditSheet extends StatefulWidget {
  final String pageUrl;
  final Future<String?> Function() readPage;
  final ProposeEdits propose;
  final ApplyEdits apply;
  final UndoEdits undo;
  final PreviewEdits? preview;

  const _PageEditSheet({
    required this.pageUrl,
    required this.readPage,
    required this.propose,
    required this.apply,
    required this.undo,
    this.preview,
  });

  @override
  State<_PageEditSheet> createState() => _PageEditSheetState();
}

class _PageEditSheetState extends State<_PageEditSheet> {
  final _req = TextEditingController();
  PageEditPlan? _plan;
  List<EditPreview> _previews = const [];
  bool _busy = false;
  bool _applied = false;
  String? _error;

  String get _host => (Uri.tryParse(widget.pageUrl)?.host ?? '').toLowerCase();

  @override
  void dispose() {
    _req.dispose();
    super.dispose();
  }

  Future<void> _setOwned(AppState app, bool on) async {
    final h = _host;
    if (h.isEmpty) return;
    final list = List<String>.from(app.ownedSites);
    if (on) {
      if (!list.contains(h)) list.add(h);
    } else {
      list.remove(h);
    }
    await app.setOwnedSites(list);
    if (mounted) setState(() {});
  }

  Future<void> _propose(AppState app) async {
    final text = _req.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _plan = null;
      _applied = false;
    });
    try {
      // Isi halaman hanya dikirim bila pengguna mengizinkan AI membaca layar.
      final ctx = app.aiReadScreen ? await widget.readPage() : null;
      final raw = await widget.propose(text, ctx);
      final plan = PageEditor.parse(
        raw,
        pageUrl: widget.pageUrl,
        owned: app.ownedSites,
      );
      // Pratinjau "sebelum" dibaca dari halaman, tanpa mengubahnya.
      var previews = <EditPreview>[];
      if (plan.edits.isNotEmpty && widget.preview != null) {
        try {
          previews = await widget.preview!(plan);
        } catch (_) {
          previews = const [];
        }
      }
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _previews = previews;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _apply() async {
    final plan = _plan;
    if (plan == null || plan.isEmpty) return;
    setState(() => _busy = true);
    try {
      final n = await widget.apply(plan);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _applied = n > 0;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(n > 0
            ? '$n elemen diubah. Ketuk "Batalkan" untuk mengembalikan.'
            : 'Tidak ada elemen yang cocok di halaman ini.'),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _undo() async {
    setState(() => _busy = true);
    final n = await widget.undo();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _applied = false;
      _plan = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Perubahan dibatalkan ($n).')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final owned = PageEditor.originAllowed(widget.pageUrl, app.ownedSites);
    final plan = _plan;
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Edit halaman', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(_host.isEmpty ? 'Halaman ini' : _host,
                style: theme.textTheme.bodyMedium),
            SpringSwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Situs ini milik saya'),
              subtitle: const Text(
                  'Hanya situs milik kamu yang bisa diedit. Subdomain ikut tercakup.'),
              value: owned,
              onChanged: _host.isEmpty ? null : (v) => _setOwned(app, v),
            ),
            const Text(
              'Perubahan hanya ada di halaman ini dan hilang saat dimuat ulang. '
              'Tidak disimpan ke server situs.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _req,
              enabled: owned && !_busy,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Mis. ubah judul jadi "Promo Akhir Tahun", sembunyikan banner',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: owned && !_busy ? () => _propose(app) : null,
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Minta usulan AI'),
            ),
            if (_busy) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            if (plan != null) ...[
              const SizedBox(height: 12),
              if (plan.edits.isEmpty)
                const Text('AI tidak mengusulkan perubahan yang aman.'),
              for (var i = 0; i < plan.edits.length; i++)
                _EditCompare(
                  edit: plan.edits[i],
                  preview: i < _previews.length ? _previews[i] : EditPreview.none,
                  hasPreview: widget.preview != null,
                ),
              for (final r in plan.rejected)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.block, color: theme.colorScheme.error),
                  title: Text(r),
                ),
              const SizedBox(height: 8),
              if (plan.edits.isNotEmpty)
                FilledButton(
                  onPressed: _busy ? null : _apply,
                  child: Text('Terapkan ${plan.edits.length} perubahan'),
                ),
            ],
            if (_applied) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _undo,
                icon: const Icon(Icons.undo),
                label: const Text('Batalkan semua perubahan'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Satu perubahan dengan perbandingan "sebelum" dan "sesudah".
class _EditCompare extends StatelessWidget {
  const _EditCompare({required this.edit, required this.preview, required this.hasPreview});
  final PageEdit edit;
  final EditPreview preview;
  final bool hasPreview;

  String _clip(String t, int n) => t.length > n ? '${t.substring(0, n)}…' : t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mono = theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace');
    final String before;
    final String after;
    switch (edit.kind) {
      case PageEditKind.setText:
        before = !hasPreview
            ? '(pratinjau tidak tersedia)'
            : preview.count == 0
                ? 'Tidak ada elemen cocok'
                : '${preview.count} elemen\n${preview.before.map((t) => '• ${t.isEmpty ? '(kosong)' : t}').join('\n')}';
        after = _clip(edit.value, 240);
      case PageEditKind.hide:
        before = !hasPreview
            ? '(pratinjau tidak tersedia)'
            : preview.count == 0
                ? 'Tidak ada elemen cocok'
                : '${preview.count} elemen tampil\n${preview.before.map((t) => '• ${t.isEmpty ? '(tanpa teks)' : t}').join('\n')}';
        after = 'Disembunyikan';
      case PageEditKind.addCss:
        before = '(tidak ada)';
        after = _clip(edit.value, 240);
    }
    final noMatch = hasPreview &&
        edit.kind != PageEditKind.addCss &&
        preview.count == 0;

    Widget col(String label, String body, Color? color) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color?.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.labelSmall),
                const SizedBox(height: 4),
                Text(body, style: mono),
              ],
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(edit.describe(), style: theme.textTheme.bodyMedium),
          const SizedBox(height: 6),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                col('Sebelum', before, null),
                const SizedBox(width: 8),
                col('Sesudah', after, theme.colorScheme.primary),
              ],
            ),
          ),
          if (noMatch)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Selector tidak cocok dengan elemen apa pun di halaman ini, jadi perubahan ini tidak berpengaruh.',
                style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}
