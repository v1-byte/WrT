import 'package:flutter/material.dart';
import '../services/media_sniffer.dart';
import 'motion.dart';

/// Daftar aset yang terbaca di halaman. Pengguna memilih berkas lalu mengetuk
/// Unduh; setiap berkas diteruskan ke [onDownload] (Download Manager Android).
class AssetsSheet extends StatefulWidget {
  final List<DetectedAsset> assets;

  /// Mengantre satu unduhan; true bila berhasil dimulai.
  final Future<bool> Function(DetectedAsset asset) onDownload;

  /// Memindai ulang halaman (mis. setelah video mulai diputar).
  final Future<List<DetectedAsset>> Function() onRescan;

  /// Bila tidak null, unduhan dimatikan dan alasannya ditampilkan.
  final String? blockedReason;

  /// Controller dari DraggableScrollableSheet agar daftar ikut tergulung.
  final ScrollController? scrollController;

  const AssetsSheet({
    super.key,
    required this.assets,
    required this.onDownload,
    required this.onRescan,
    this.blockedReason,
    this.scrollController,
  });

  static Future<void> show(
    BuildContext context, {
    required List<DetectedAsset> assets,
    required Future<bool> Function(DetectedAsset asset) onDownload,
    required Future<List<DetectedAsset>> Function() onRescan,
    String? blockedReason,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        builder: (ctx, scroll) => AssetsSheet(
          assets: assets,
          onDownload: onDownload,
          onRescan: onRescan,
          blockedReason: blockedReason,
          scrollController: scroll,
        ),
      ),
    );
  }

  @override
  State<AssetsSheet> createState() => _AssetsSheetState();
}

class _AssetsSheetState extends State<AssetsSheet> {
  late List<DetectedAsset> _assets = widget.assets;
  final Set<String> _selected = {};
  AssetKind? _filter;
  bool _busy = false;
  String? _status;
  double? _progress;

  List<DetectedAsset> get _visible =>
      _filter == null ? _assets : _assets.where((a) => a.kind == _filter).toList();

  bool get _blocked => widget.blockedReason != null;

  IconData _icon(AssetKind k) => switch (k) {
        AssetKind.video => Icons.movie_outlined,
        AssetKind.audio => Icons.audiotrack_outlined,
        AssetKind.game => Icons.sports_esports_outlined,
        AssetKind.archive => Icons.folder_zip_outlined,
        AssetKind.document => Icons.description_outlined,
        AssetKind.image => Icons.image_outlined,
        AssetKind.stream => Icons.stream,
      };

  Future<void> _rescan() async {
    setState(() {
      _busy = true;
      _status = 'Memindai ulang…';
    });
    final list = await widget.onRescan();
    if (!mounted) return;
    setState(() {
      _assets = list;
      _selected.removeWhere((u) => !list.any((a) => a.url == u));
      _busy = false;
      _status = '${list.length} aset ditemukan';
    });
  }

  Future<void> _download(List<DetectedAsset> items) async {
    final todo = items.where((a) => a.downloadable).toList();
    if (todo.isEmpty || _busy || _blocked) return;
    setState(() {
      _busy = true;
      _progress = 0;
    });
    var ok = 0;
    for (var i = 0; i < todo.length; i++) {
      if (!mounted) return;
      setState(() => _status = 'Mengantre ${i + 1}/${todo.length}…');
      if (await widget.onDownload(todo[i])) ok++;
      if (mounted) setState(() => _progress = (i + 1) / todo.length);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _progress = null;
      _status = '$ok dari ${todo.length} unduhan dimulai. '
          'Pantau notifikasi atau folder Download.';
      _selected.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final kinds = [for (final k in AssetKind.values) if (_assets.any((a) => a.kind == k)) k];
    final vis = _visible;
    final visDl = vis.where((a) => a.downloadable).toList();
    final chosen = _assets.where((a) => _selected.contains(a.url)).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text('Aset halaman (${_assets.length})',
                    style: Theme.of(context).textTheme.titleMedium),
              ),
              IconButton(
                tooltip: 'Pindai ulang',
                onPressed: _busy ? null : _rescan,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        if (_blocked)
          Reveal(
            offset: const Offset(0, -0.2),
            child: Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(widget.blockedReason!),
          ),
          ),
        if (kinds.length > 1)
          SizedBox(
            height: MediaQuery.textScalerOf(context).scale(44),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: const Text('Semua'),
                    selected: _filter == null,
                    onSelected: (_) => setState(() => _filter = null),
                  ),
                ),
                for (final k in kinds)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text('${k.label} (${_assets.where((a) => a.kind == k).length})'),
                      selected: _filter == k,
                      onSelected: (_) => setState(() => _filter = k),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: _assets.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Belum ada berkas yang terbaca. Putar videonya atau '
                      'gulir halaman dulu, lalu ketuk Pindai ulang.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  controller: widget.scrollController,
                  itemCount: vis.length,
                  itemBuilder: (ctx, i) {
                    final a = vis[i];
                    final dl = a.downloadable;
                    return Reveal(
                      index: i,
                      offset: const Offset(0.08, 0),
                      child: CheckboxListTile(
                      dense: true,
                      value: _selected.contains(a.url),
                      onChanged: (dl && !_blocked)
                          ? (v) => setState(() {
                                v == true
                                    ? _selected.add(a.url)
                                    : _selected.remove(a.url);
                              })
                          : null,
                      secondary: Icon(_icon(a.kind)),
                      title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        dl
                            ? Uri.parse(a.url).host
                            : 'Stream HLS/DASH — tidak didukung',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    );
                  },
                ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: _busy && _progress != null
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: _progress!),
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                    builder: (context, v, _) => ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(value: v, minHeight: 6),
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          transitionBuilder: (w, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 0.4), end: Offset.zero)
                  .animate(a),
              child: w,
            ),
          ),
          child: _status == null
              ? const SizedBox(width: double.infinity, key: ValueKey('none'))
              : Padding(
                  key: ValueKey(_status),
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(_status!,
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Pressable(
                    child: OutlinedButton(
                    onPressed: (_busy || _blocked || visDl.isEmpty)
                        ? null
                        : () => setState(() {
                              final all = visDl.every((a) => _selected.contains(a.url));
                              for (final a in visDl) {
                                all ? _selected.remove(a.url) : _selected.add(a.url);
                              }
                            }),
                    child: const Text('Pilih semua'),
                  ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Pressable(
                    child: FilledButton.icon(
                      onPressed: (_busy || _blocked || chosen.isEmpty)
                          ? null
                          : () => _download(chosen),
                      icon: const Icon(Icons.download),
                      label: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
                        child: Text('Unduh (${chosen.length})',
                            key: ValueKey(chosen.length)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
