import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/har_capture.dart';
import '../services/recording_export.dart';
import '../utils/app_version.dart';
import 'har_preview_screen.dart';

/// Berkas HAR yang tersimpan di folder har/, terpisah dari ZIP rekam halaman.
/// Dari sini: lihat isi dan saring (lalu simpan salinan), bagikan, atau hapus.
class HarFilesScreen extends StatefulWidget {
  const HarFilesScreen({super.key});

  @override
  State<HarFilesScreen> createState() => _HarFilesScreenState();
}

class _HarFilesScreenState extends State<HarFilesScreen> {
  static final _fmt = DateFormat('dd MMM yyyy · HH:mm');
  List<RecordingFile>? _files;
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final f = await listHarFiles();
      if (mounted) {
        setState(() {
          _files = f;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  static String _fmtBytes(int n) {
    if (n < 1024) return '$n B';
    if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
    return '${(n / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  Future<bool> _confirm(String title, String body, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
          ],
        ),
      ) ==
      true;

  Future<void> _delete(RecordingFile r) async {
    try {
      await deleteHarFile(r.path);
      _snack('${r.name} dihapus.');
    } catch (e) {
      _snack('Gagal menghapus: $e');
    }
    await _load();
  }

  Future<void> _deleteAll() async {
    final files = _files ?? const <RecordingFile>[];
    if (files.isEmpty) return;
    if (!await _confirm(
      'Hapus semua berkas HAR?',
      '${files.length} berkas HAR akan dihapus dari perangkat dan tidak bisa dikembalikan.',
      'Hapus',
    )) {
      return;
    }
    final n = await deleteAllIn(await harDir(), '.har');
    _snack('$n berkas dihapus.');
    await _load();
  }

  Future<void> _share(RecordingFile r) async {
    try {
      await shareHarFile(r.path);
    } catch (e) {
      _snack('Lembar bagikan gagal dibuka: $e');
    }
  }

  /// Membuka berkas di pratinjau. Hanya salinan hasil saringan yang disimpan
  /// (sebagai berkas baru); berkas asli tidak pernah diubah.
  Future<void> _open(RecordingFile r) async {
    if (_busy) return;
    setState(() => _busy = true);
    HarCaptureData data;
    try {
      final text = await File(r.path).readAsString();
      data = await compute(HarCaptureData.fromHarJson, text);
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _snack('Tidak bisa membaca ${r.name}: $e');
      return;
    }
    if (mounted) setState(() => _busy = false);
    if (!mounted) return;
    final res = await Navigator.of(context).push<HarPreviewResult>(MaterialPageRoute(
      builder: (_) => HarPreviewScreen(capture: data, fromFile: true, fileName: r.name),
    ));
    if (res == null || res.action != HarPreviewAction.save || res.data == null) return;
    final base = r.name.replaceFirst(RegExp(r'\.har$', caseSensitive: false), '');
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
    final name = '${base}_tersaring_$stamp.har';
    try {
      await saveHarFile(
          await HarCaptureRecorder.toHarJsonAsync(res.data!, appVersion: kAppVersion), name);
      _snack('Salinan tersaring disimpan: $name (${res.data!.entries.length} permintaan).');
    } catch (e) {
      _snack('Gagal menyimpan salinan: $e');
    }
    await _load();
  }

  void _actions(RecordingFile r) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(r.name),
              subtitle: Text('${_fmtBytes(r.size)} · ${_fmt.format(r.modified)}'),
            ),
            ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: const Text('Lihat isi & saring'),
              onTap: () {
                Navigator.pop(ctx);
                _open(r);
              },
            ),
            ListTile(
              leading: const Icon(Icons.ios_share),
              title: const Text('Bagikan'),
              onTap: () {
                Navigator.pop(ctx);
                _share(r);
              },
            ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
              title: const Text('Hapus'),
              onTap: () async {
                Navigator.pop(ctx);
                if (await _confirm('Hapus berkas HAR?', r.name, 'Hapus')) await _delete(r);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final files = _files;
    final shown = files ?? const <RecordingFile>[];
    final totalSize = shown.fold<int>(0, (a, f) => a + f.size);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Berkas HAR'),
        actions: [
          IconButton(
            tooltip: 'Hapus semua',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: shown.isEmpty ? null : _deleteAll,
          ),
        ],
      ),
      body: _error != null
          ? Center(child: Text('Gagal membaca folder HAR: $_error'))
          : files == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Rekaman jaringan (HAR) disimpan di folder terpisah dari '
                              'rekam halaman (ZIP). Berkas hanya ada di perangkat ini.',
                              style: TextStyle(color: cs.onSurfaceVariant),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${shown.length} berkas · ${_fmtBytes(totalSize)}',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      if (_busy) const LinearProgressIndicator(),
                      if (shown.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(
                            child: Text(
                              'Belum ada berkas HAR. Nyalakan HAR lewat menu ⋮ di WRT Web, '
                              'rekam, lalu hentikan dan simpan.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      for (final r in shown)
                        Dismissible(
                          key: ValueKey(r.path),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            color: cs.errorContainer,
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            child: const Icon(Icons.delete_outline),
                          ),
                          confirmDismiss: (_) => _confirm('Hapus berkas HAR?', r.name, 'Hapus'),
                          onDismissed: (_) {
                            // Lepas dari daftar seketika (syarat Dismissible).
                            setState(() => _files?.remove(r));
                            _delete(r);
                          },
                          child: ListTile(
                            leading: const Icon(Icons.network_check),
                            title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${_fmtBytes(r.size)} · ${_fmt.format(r.modified)}'),
                            onTap: () => _open(r),
                            trailing: IconButton(
                              tooltip: 'Pilihan',
                              icon: const Icon(Icons.more_vert),
                              onPressed: () => _actions(r),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }
}
