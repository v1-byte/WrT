import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/zip_preview.dart';

class _Row {
  const _Row(this.method, this.url, this.host, this.type, this.status, this.ms, this.bytes);
  final String method, url, host, type;
  final int status; // -1 bila tidak ada (tab Resource)
  final int ms;
  final int bytes;
}

/// Pratinjau ZIP rekam halaman: daftar permintaan dan resource, dengan filter
/// status (permintaan saja), tipe, domain, dan pencarian URL. Hanya membaca.
class ZipPreviewScreen extends StatefulWidget {
  const ZipPreviewScreen({super.key, required this.view, required this.fileName});
  final RecordingZipView view;
  final String fileName;

  @override
  State<ZipPreviewScreen> createState() => _ZipPreviewScreenState();
}

class _ZipPreviewScreenState extends State<ZipPreviewScreen> {
  bool _onRequests = true;
  int _status = -1; // -1 semua; 0 gagal; 2..5 kelas status
  String _type = '';
  String _host = '';
  String _query = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<_Row> get _all => _onRequests
      ? [
          for (final r in widget.view.requests)
            _Row(r.method, r.url, r.host, r.type, r.status, r.durationMs, -1),
        ]
      : [
          for (final r in widget.view.resources)
            _Row('', r.url, r.host, r.type, -1, r.durationMs, r.bytes),
        ];

  static String _fmtBytes(int n) {
    if (n < 0) return '?';
    if (n < 1024) return '$n B';
    if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
    return '${(n / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  static int _statusClass(int s) => s == 0 ? 0 : s ~/ 100;

  Color _statusColor(int s) {
    if (s == 0) return Colors.grey;
    if (s < 300) return Colors.green.shade600;
    if (s < 400) return Colors.blue.shade600;
    if (s < 500) return Colors.orange.shade700;
    return Colors.red.shade600;
  }

  bool get _narrowed =>
      _status != -1 || _type.isNotEmpty || _host.isNotEmpty || _query.isNotEmpty;

  void _reset() {
    _search.clear();
    setState(() {
      _status = -1;
      _type = '';
      _host = '';
      _query = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final all = _all;

    // Pilihan domain dan tipe mengikuti tab yang sedang dibuka.
    final hostCounts = <String, int>{};
    final typeSet = <String>{};
    for (final r in all) {
      hostCounts[r.host] = (hostCounts[r.host] ?? 0) + 1;
      typeSet.add(r.type);
    }
    final hosts = hostCounts.entries.toList()
      ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
    final types = typeSet.toList()..sort();
    final host = hostCounts.containsKey(_host) ? _host : '';
    final type = typeSet.contains(_type) ? _type : '';
    final q = _query.toLowerCase();

    final visible = [
      for (final r in all)
        if ((_status == -1 || !_onRequests || _statusClass(r.status) == _status) &&
            (type.isEmpty || r.type == type) &&
            (host.isEmpty || r.host == host) &&
            (q.isEmpty || r.url.toLowerCase().contains(q)))
          r,
    ];

    final v = widget.view;
    return Scaffold(
      appBar: AppBar(title: Text(widget.fileName, overflow: TextOverflow.ellipsis)),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (v.error != null) Text(v.error!, style: TextStyle(color: cs.error)),
                  if (v.pageUrl.isNotEmpty)
                    Text(v.title.isEmpty ? v.pageUrl : '${v.title}\n${v.pageUrl}',
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 8),
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(value: true, label: Text('Permintaan (${v.requests.length})')),
                      ButtonSegment(value: false, label: Text('Resource (${v.resources.length})')),
                    ],
                    selected: {_onRequests},
                    onSelectionChanged: (s) => setState(() {
                      _onRequests = s.first;
                      _host = '';
                      _type = '';
                    }),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Cari URL',
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: _narrowed
                      ? IconButton(
                          tooltip: 'Reset filter',
                          icon: const Icon(Icons.filter_alt_off_outlined),
                          onPressed: _reset,
                        )
                      : null,
                ),
                onChanged: (s) => setState(() => _query = s.trim()),
              ),
            ),
          ),
          if (_onRequests)
            SliverToBoxAdapter(
              child: _chipRow([
                for (final (value, label) in const [
                  (-1, 'Semua status'),
                  (2, '2xx'),
                  (3, '3xx'),
                  (4, '4xx'),
                  (5, '5xx'),
                  (0, 'Gagal'),
                ])
                  (
                    label,
                    _status == value,
                    () => setState(() => _status = value),
                  ),
              ]),
            ),
          if (types.length > 1)
            SliverToBoxAdapter(
              child: _chipRow([
                ('Semua tipe', type.isEmpty, () => setState(() => _type = '')),
                for (final t in types)
                  (t, type == t, () => setState(() => _type = t)),
              ]),
            ),
          if (hosts.length > 1)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: DropdownButtonFormField<String>(
                  value: host,
                  isDense: true,
                  decoration: const InputDecoration(
                      labelText: 'Domain', border: OutlineInputBorder()),
                  items: [
                    DropdownMenuItem(value: '', child: Text('Semua domain (${all.length})')),
                    for (final h in hosts)
                      DropdownMenuItem(
                        value: h.key,
                        child: Text(
                            '${h.key.isEmpty ? '(tanpa host)' : h.key} · ${h.value}',
                            overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (s) => setState(() => _host = s ?? ''),
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('${visible.length} dari ${all.length} tampil',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
          if (visible.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: Text('Tidak ada yang cocok dengan filter.')),
            )
          else
            SliverList.builder(
              itemCount: visible.length,
              itemBuilder: (context, i) {
                final r = visible[i];
                final path = Uri.tryParse(r.url)?.path ?? r.url;
                return ListTile(
                  dense: true,
                  leading: r.status < 0
                      ? const Icon(Icons.insert_drive_file_outlined)
                      : Container(
                          width: 44,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          decoration: BoxDecoration(
                            color: _statusColor(r.status).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          alignment: Alignment.center,
                          child: Text(r.status == 0 ? '—' : '${r.status}',
                              style: TextStyle(
                                  color: _statusColor(r.status), fontWeight: FontWeight.w600)),
                        ),
                  title: Text(
                    _onRequests ? '${r.method} ${path.isEmpty ? '/' : path}' : (path.isEmpty ? '/' : path),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      r.host,
                      r.type,
                      if (r.bytes >= 0) _fmtBytes(r.bytes),
                      if (r.ms > 0) '${r.ms} ms',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                  onLongPress: () {
                    Clipboard.setData(ClipboardData(text: r.url));
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(const SnackBar(content: Text('URL disalin.')));
                  },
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
              const Expanded(
                child: Text('Tekan lama baris untuk menyalin satu URL.',
                    style: TextStyle(fontSize: 12)),
              ),
              FilledButton.icon(
                onPressed: visible.isEmpty
                    ? null
                    : () {
                        Clipboard.setData(
                            ClipboardData(text: visible.map((r) => r.url).join('\n')));
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(SnackBar(
                              content: Text('${visible.length} URL disalin.')));
                      },
                icon: const Icon(Icons.copy, size: 18),
                label: Text('Salin URL (${visible.length})'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chipRow(List<(String, bool, VoidCallback)> items) => SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final (label, selected, onTap) in items)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  label: Text(label),
                  selected: selected,
                  onSelected: (_) => onTap(),
                ),
              ),
          ],
        ),
      );
}
