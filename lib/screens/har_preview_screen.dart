import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/har_capture.dart';
import '../services/har_entry_tools.dart';

enum HarPreviewAction { save, discard }

class HarPreviewResult {
  const HarPreviewResult(this.action, [this.data]);
  final HarPreviewAction action;

  /// Hasil yang sudah disaring domain (untuk [HarPreviewAction.save]).
  final HarCaptureData? data;
}

/// Pratinjau isi HAR sebelum ekspor: ringkasan, saring domain (ikut ke
/// berkas), cari URL (hanya tampilan), dan rincian tiap entri.
///
/// [fromFile]: dibuka dari layar Berkas HAR; tombol utama menyimpan salinan
/// tersaring sebagai berkas baru, bukan rekaman baru, dan tidak ada tombol Buang.
/// Tanpa [fromFile]: tombol utama menulis rekaman yang baru dihentikan ke
/// Berkas HAR. Membagikan berkas adalah langkah terpisah setelah itu.
class HarPreviewScreen extends StatefulWidget {
  const HarPreviewScreen({super.key, required this.capture, this.fromFile = false, this.fileName});

  final HarCaptureData capture;
  final bool fromFile;
  final String? fileName;

  @override
  State<HarPreviewScreen> createState() => _HarPreviewScreenState();
}

class _HarPreviewScreenState extends State<HarPreviewScreen> {
  final Set<String> _excluded = {};
  final _search = TextEditingController();
  String _query = '';
  String _type = '';
  /// -1 = semua; 0 = gagal (tanpa status); 2..5 = kelas 2xx..5xx.
  int _status = -1;
  late final List<MapEntry<String, int>> _hosts = widget.capture.hostCounts();
  // Entri yang memuat nilai tersamarkan (dihitung sekali).
  late final Set<Map<String, dynamic>> _redacted = Set.identity()
    ..addAll(widget.capture.entries.where((e) => jsonEncode(e).contains('[redacted')));

  String get _mainHost {
    for (final p in widget.capture.pages) {
      final h = Uri.tryParse('${p['_url'] ?? ''}')?.host ?? '';
      if (h.isNotEmpty) return h;
    }
    return _hosts.isEmpty ? '' : _hosts.first.key;
  }

  /// Dua label terakhir (cukup untuk sebagian besar domain; co.id dsb.
  /// memakai tiga).
  static String _site(String host) {
    final parts = host.split('.');
    if (parts.length <= 2) return host;
    final two = parts.sublist(parts.length - 2).join('.');
    const sld = {'co', 'com', 'net', 'org', 'ac', 'go', 'or', 'web', 'my', 'sch', 'gov', 'edu'};
    if (parts.length >= 3 && sld.contains(parts[parts.length - 2])) {
      return parts.sublist(parts.length - 3).join('.');
    }
    return two;
  }

  void _onlyMainSite() {
    final site = _site(_mainHost);
    setState(() {
      _excluded
        ..clear()
        ..addAll([for (final h in _hosts) if (_site(h.key) != site) h.key]);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  HarCaptureData get _filtered => widget.capture.withoutHosts(_excluded);

  static int _statusOf(Map<String, dynamic> e) {
    final v = (e['response'] as Map?)?['status'];
    return v is num ? v.toInt() : 0;
  }

  static int _statusClass(int s) => s == 0 ? 0 : s ~/ 100;

  /// Filter yang ikut ke ekspor: status dan tipe. Domain sudah ditangani di [_filtered].
  bool _matchesScope(Map<String, dynamic> e) {
    if (_status != -1) {
      final s = _statusOf(e);
      // "Gagal" hanya untuk fetch/XHR yang gagal. Resource dari Resource Timing
      // atau onLoadResource tanpa status bukan kegagalan, hanya tidak diketahui.
      final failed = isFailedHarEntry(e);
      if (_status == 0 ? !failed : _statusClass(s) != _status) return false;
    }
    if (_type.isNotEmpty && _typeOf(e) != _type) return false;
    return true;
  }

  /// Filter yang mengubah isi berkas hasil simpan (tanpa pencarian URL, yang
  /// hanya memengaruhi tampilan).
  bool get _narrowedExport => _excluded.isNotEmpty || _status != -1 || _type.isNotEmpty;

  bool get _narrowed => _narrowedExport || _query.isNotEmpty;

  void _resetFilters() {
    _search.clear();
    setState(() {
      _excluded.clear();
      _status = -1;
      _type = '';
      _query = '';
    });
  }

  static String _typeOf(Map<String, dynamic> e) {
    final t = e['_resourceType'];
    if (t is String && t.isNotEmpty) return t;
    return 'fetch';
  }

  static String _fmtBytes(num n) {
    if (n < 0) return '?';
    if (n < 1024) return '${n.toInt()} B';
    if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
    return '${(n / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  static String _fmtMs(double ms) =>
      ms < 1000 ? '${ms.round()} ms' : '${(ms / 1000).toStringAsFixed(1)} dtk';

  Color _statusColor(BuildContext context, int s) {
    if (s == 0) return Theme.of(context).colorScheme.outline;
    if (s < 300) return Colors.green.shade600;
    if (s < 400) return Colors.blue.shade600;
    if (s < 500) return Colors.orange.shade700;
    return Colors.red.shade600;
  }

  void _copy(BuildContext ctx, String text, String done) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(ctx)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(done)));
  }

  void _showEntry(Map<String, dynamic> e) {
    final req = e['request'] as Map;
    final url = '${req['url']}';
    final sections = harDetailSections(e);
    final body = harResponseText(e);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (ctx, sc) => Column(
          children: [
            ListTile(
              title: Text('${req['method']} ${harStatusOf(e) == 0 ? '—' : harStatusOf(e)}'),
              subtitle: Text(url, maxLines: 3, overflow: TextOverflow.ellipsis),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.link, size: 18),
                      label: const Text('URL'),
                      onPressed: () => _copy(ctx, url, 'URL disalin.'),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.terminal, size: 18),
                      label: const Text('cURL'),
                      onPressed: () => _copy(
                        ctx,
                        harCurl(e),
                        'Perintah cURL disalin. Nilai [redacted] perlu diganti sendiri.',
                      ),
                    ),
                    if (body != null)
                      ActionChip(
                        avatar: const Icon(Icons.data_object, size: 18),
                        label: const Text('Isi respons'),
                        onPressed: () => _copy(ctx, body, 'Isi respons disalin.'),
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.code, size: 18),
                      label: const Text('JSON mentah'),
                      onPressed: () => _copy(
                        ctx,
                        const JsonEncoder.withIndent('  ').convert(e),
                        'JSON entri disalin.',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                controller: sc,
                padding: const EdgeInsets.all(12),
                children: [
                  for (final sec in sections) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 4),
                      child: Text(sec.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    SelectableText(
                      sec.body,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDiscard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Buang rekaman HAR?'),
        content: Text('${widget.capture.entries.length} permintaan akan dihapus dan tidak bisa dikembalikan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Buang')),
        ],
      ),
    );
    if (ok == true && mounted) Navigator.pop(context, const HarPreviewResult(HarPreviewAction.discard));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final filtered = _filtered;
    final q = _query.toLowerCase();
    final types = <String>{for (final e in filtered.entries) _typeOf(e)}.toList()..sort();
    // Yang disimpan = domain + status + tipe. Pencarian URL hanya memengaruhi tampilan.
    final exportData = filtered.keepWhere(_matchesScope);
    final visible = [
      for (final e in exportData.entries)
        if (q.isEmpty || '${(e['request'] as Map)['url']}'.toLowerCase().contains(q)) e,
    ];
    final total = widget.capture.entries.length;
    final kept = exportData.entries.length;
    final redacted = exportData.entries.where(_redacted.contains).length;
    final sum = summarizeHar(exportData.entries);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.fromFile ? (widget.fileName ?? 'Berkas HAR') : 'Pratinjau HAR'),
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  Text('${visible.length} dari $total permintaan',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('${exportData.pages.length} halaman'),
                  if (sum.bytes > 0) Text('isi ${_fmtBytes(sum.bytes)}'),
                  if (sum.spanMs > 0) Text('rentang ${_fmtMs(sum.spanMs)}'),
                  if (sum.failed > 0)
                    Text('${sum.failed} gagal', style: TextStyle(color: cs.error)),
                  if (!widget.fromFile)
                    const Text('Belum disimpan: tombol simpan menulis berkas HAR.'),
                  if (redacted > 0) Text('$redacted entri berisi nilai tersamarkan'),
                  if (widget.capture.dropped > 0)
                    Text('${widget.capture.dropped} tidak tercatat (batas penuh)',
                        style: TextStyle(color: Colors.orange.shade800)),
                ],
              ),
            ),
          ),
          if (_hosts.length > 1)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    const Expanded(child: Text('Domain yang ikut diekspor')),
                    TextButton(onPressed: () => setState(_excluded.clear), child: const Text('Semua')),
                    if (_mainHost.isNotEmpty)
                      TextButton(onPressed: _onlyMainSite, child: const Text('Situs utama saja')),
                  ],
                ),
              ),
            ),
          if (_hosts.length > 1)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 0,
                  children: [
                    for (final h in _hosts)
                      FilterChip(
                        label: Text('${h.key.isEmpty ? '(tanpa host)' : h.key} · ${h.value}'),
                        selected: !_excluded.contains(h.key),
                        onSelected: (v) => setState(() => v ? _excluded.remove(h.key) : _excluded.add(h.key)),
                      ),
                  ],
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Cari URL (hanya tampilan)',
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: _narrowed
                      ? IconButton(
                          tooltip: 'Reset filter',
                          icon: const Icon(Icons.filter_alt_off_outlined),
                          onPressed: _resetFilters,
                        )
                      : null,
                ),
                onChanged: (v) => setState(() => _query = v.trim()),
              ),
            ),
          ),
          if (types.length > 1)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final t in ['', ...types])
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: Text(t.isEmpty ? 'Semua jenis' : t),
                          selected: _type == t,
                          onSelected: (_) => setState(() => _type = t),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final (value, label) in const [
                    (-1, 'Semua status'),
                    (2, '2xx'),
                    (3, '3xx'),
                    (4, '4xx'),
                    (5, '5xx'),
                    (0, 'Gagal'),
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        label: Text(label),
                        selected: _status == value,
                        onSelected: (_) => setState(() => _status = value),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (visible.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: Text('Tidak ada permintaan yang cocok.')),
            )
          else
            SliverList.builder(
              itemCount: visible.length,
              itemBuilder: (context, i) {
                final e = visible[i];
                final req = e['request'] as Map;
                final res = e['response'] as Map;
                final uri = Uri.tryParse('${req['url']}');
                final status = res['status'] is num ? (res['status'] as num).toInt() : 0;
                final size = (res['content'] is Map ? (res['content'] as Map)['size'] : null);
                final ms = e['time'] is num ? (e['time'] as num).round() : 0;
                return ListTile(
                  dense: true,
                  leading: Container(
                    width: 44,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    decoration: BoxDecoration(
                      color: _statusColor(context, status).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    alignment: Alignment.center,
                    child: Text(status == 0 ? '—' : '$status',
                        style: TextStyle(color: _statusColor(context, status), fontWeight: FontWeight.w600)),
                  ),
                  title: Text(
                    '${req['method']} ${uri == null ? req['url'] : (uri.path.isEmpty ? '/' : uri.path)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${uri?.host ?? ''} · ${_typeOf(e)} · ${_fmtBytes(size is num ? size : -1)} · $ms ms',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                  onTap: () => _showEntry(e),
                );
              },
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              if (!widget.fromFile)
                TextButton.icon(
                  onPressed: _confirmDiscard,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Buang'),
                ),
              const Spacer(),
              FilledButton.icon(
                onPressed: kept == 0 || (widget.fromFile && !_narrowedExport)
                    ? null
                    : () => Navigator.pop(context, HarPreviewResult(HarPreviewAction.save, exportData)),
                icon: const Icon(Icons.save_outlined),
                label: Text(widget.fromFile ? 'Simpan salinan ($kept)' : 'Simpan ke Berkas HAR ($kept)'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
