import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/recording_export.dart';
import '../services/zip_preview.dart';
import 'zip_preview_screen.dart';

/// Daftar ZIP dari fitur rekam halaman (folder recordings/): lihat isi,
/// bagikan, hapus. Berkas HAR punya folder dan layar sendiri ([HarFilesScreen]).
class RecordingsScreen extends StatefulWidget {
  const RecordingsScreen({super.key});

  @override
  State<RecordingsScreen> createState() => _RecordingsScreenState();
}

class _RecordingsScreenState extends State<RecordingsScreen> {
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
      final f = await listRecordingFiles();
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
      await deleteRecordingFile(r.path);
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
      'Hapus semua rekaman halaman?',
      '${files.length} berkas ZIP akan dihapus dari perangkat dan tidak bisa dikembalikan.',
      'Hapus',
    )) {
      return;
    }
    final n = await deleteAllIn(await recordingsDir(), '.zip');
    _snack('$n berkas dihapus.');
    await _load();
  }

  Future<void> _share(RecordingFile r) async {
    try {
      await shareRecordingZip(r.path);
    } catch (e) {
      _snack('Lembar bagikan gagal dibuka: $e');
    }
  }

  Future<void> _openZip(RecordingFile r) async {
    if (_busy) return;
    setState(() => _busy = true);
    RecordingZipView view;
    try {
      final bytes = await File(r.path).readAsBytes();
      view = await compute(readRecordingZip, bytes);
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _snack('Tidak bisa membuka ${r.name}: $e');
      return;
    }
    if (mounted) setState(() => _busy = false);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ZipPreviewScreen(view: view, fileName: r.name),
    ));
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
              title: const Text('Lihat isi (status, tipe, domain)'),
              onTap: () {
                Navigator.pop(ctx);
                _openZip(r);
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
                if (await _confirm('Hapus berkas?', r.name, 'Hapus')) await _delete(r);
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rekam halaman (ZIP)'),
        actions: [
          IconButton(
            tooltip: 'Hapus semua',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: shown.isEmpty ? null : _deleteAll,
          ),
        ],
      ),
      body: _error != null
          ? Center(child: Text('Gagal membaca folder rekaman: $_error'))
          : files == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Text(
                          'ZIP dari tombol "Rekam halaman" di WRT Web. '
                          '${shown.length} berkas · ${_fmtBytes(totalSize)}',
                        ),
                      ),
                      if (_busy) const LinearProgressIndicator(),
                      if (shown.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(child: Text('Belum ada rekaman halaman.')),
                        ),
                      for (final r in shown)
                        Dismissible(
                          key: ValueKey(r.path),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            color: Theme.of(context).colorScheme.errorContainer,
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            child: const Icon(Icons.delete_outline),
                          ),
                          confirmDismiss: (_) => _confirm('Hapus berkas?', r.name, 'Hapus'),
                          onDismissed: (_) {
                            // Lepas dari daftar seketika (syarat Dismissible).
                            setState(() => _files?.remove(r));
                            _delete(r);
                          },
                          child: ListTile(
                            leading: const Icon(Icons.folder_zip_outlined),
                            title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${_fmtBytes(r.size)} · ${_fmt.format(r.modified)}'),
                            onTap: () => _openZip(r),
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
