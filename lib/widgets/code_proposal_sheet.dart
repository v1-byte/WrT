import 'dart:async';
import 'package:flutter/material.dart';
import '../services/code_proposal.dart';

/// Kartu usulan: Setujui / Edit / Tolak. Tidak ada langkah yang berjalan otomatis.
class CodeProposalSheet extends StatefulWidget {
  final Future<CodeProposal> Function(String prompt) propose;
  final Future<Object?> Function(String code) run;
  final String url, initialQuestion;
  const CodeProposalSheet(
      {super.key, required this.propose, required this.run, required this.url,
      this.initialQuestion = ''});

  @override
  State<CodeProposalSheet> createState() => _State();
}

class _State extends State<CodeProposalSheet> {
  late final _ask = TextEditingController(text: widget.initialQuestion);
  final _code = TextEditingController();
  CodeProposal? _p;
  String? _result, _error;
  bool _busy = false, _edit = false;
  Completer<void>? _cancel;
  int _turn = 0;

  @override
  void dispose() {
    _turn++;
    _ask.dispose();
    _code.dispose();
    super.dispose();
  }

  CodeRisk get _risk {
    final scan = scanRisk(_code.text);
    // Kode asli: pakai label tertinggi. Kode hasil edit: dipindai ulang.
    return _code.text == _p?.code ? _p!.risk : scan;
  }

  Future<void> _request() async {
    final q = _ask.text.trim();
    if (q.isEmpty || _busy) return;
    final turn = ++_turn;
    final prompt = _result == null
        ? q
        : '$q\n\nKODE SEBELUMNYA:\n${_code.text}\nHASIL (data):\n$_result';
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final p = await widget.propose(prompt);
      if (!mounted || turn != _turn) return;
      setState(() {
        _p = p;
        _code.text = p.code;
        _result = null;
        _edit = false;
      });
    } catch (e) {
      if (mounted && turn == _turn) setState(() => _error = '$e');
    } finally {
      if (mounted && turn == _turn) setState(() => _busy = false);
    }
  }

  Future<void> _approve() async {
    if (_busy) return;
    final code = _code.text;
    if (_risk == CodeRisk.merah) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Risiko merah'),
          content: const Text(
              'Kode ini bisa mengirim data lewat jaringan atau membaca data tersimpan. Tetap jalankan?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Jalankan')),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    final cancel = _cancel = Completer<void>();
    String out;
    try {
      final v = await Future.any<Object?>([
        widget.run(code).timeout(const Duration(seconds: 15)),
        cancel.future.then((_) => throw 'Dibatalkan (kode yang sudah jalan tidak bisa dihentikan paksa)'),
      ]);
      out = safeResult(v);
    } on TimeoutException {
      out = 'Batas waktu 15 detik terlewati';
    } catch (e) {
      out = 'Galat: $e';
    }
    await addCodeLog(widget.url, code, 'disetujui', out);
    if (mounted) {
      setState(() {
        _result = out;
        _busy = false;
        _cancel = null;
      });
    }
  }

  Future<void> _reject() async {
    await addCodeLog(widget.url, _code.text, 'ditolak', 'tidak dijalankan');
    if (mounted) setState(() => _p = null);
  }

  Future<void> _showLog() async {
    final log = await readCodeLog();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Log kode'),
        content: SingleChildScrollView(
            child: SelectableText(log.isEmpty ? 'Kosong.' : log.join('\n\n'))),
      ),
    );
  }

  /// Baris yang kena aturan risiko, dengan alasan labelnya.
  List<Widget> _findingViews() {
    final f = findRisks(_code.text);
    if (f.isEmpty) return const [];
    final theme = Theme.of(context);
    Color colorOf(CodeRisk r) => switch (r) {
          CodeRisk.merah => Colors.red,
          CodeRisk.kuning => Colors.amber.shade800,
          CodeRisk.hijau => Colors.green,
        };
    return [
      Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Text('Baris berisiko (${f.length})', style: theme.textTheme.labelLarge),
      ),
      for (final x in f.take(30))
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colorOf(x.level).withValues(alpha: 0.12),
            border: Border(left: BorderSide(color: colorOf(x.level), width: 3)),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Baris ${x.line} · ${x.reason}', style: const TextStyle(fontSize: 12)),
              Text(
                x.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ],
          ),
        ),
      if (f.length > 30) Text('…dan ${f.length - 30} temuan lain'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final risk = p == null ? null : _risk;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [
              const Expanded(child: Text('Usulan kode AI')),
              TextButton(onPressed: _showLog, child: const Text('Log')),
            ]),
            TextField(
              controller: _ask,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(hintText: 'Tanya tentang halaman ini'),
            ),
            const SizedBox(height: 4),
            const Text(
              'Dikirim ke AI: teks halaman, kerangka DOM, error konsol, dan daftar URL HAR bila ada.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: _busy ? null : _request,
              child: Text(_result == null ? 'Analisis' : 'Usulkan langkah lanjutan (kirim hasil ke AI)'),
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_cancel != null)
              TextButton(
                  onPressed: () {
                    if (!(_cancel?.isCompleted ?? true)) _cancel!.complete();
                  },
                  child: const Text('Batal')),
            if (_error != null) Text(_error!),
            if (p != null) ...[
              const SizedBox(height: 12),
              Text(p.explain),
              if (_code.text.trim().isNotEmpty) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Chip(
                    avatar: Icon(Icons.circle,
                        color: const [Colors.green, Colors.amber, Colors.red][risk!.index]),
                    label: Text('Risiko ${risk.name}'),
                  ),
                ),
                TextField(
                  controller: _code,
                  readOnly: !_edit || _busy,
                  maxLines: null,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
                ..._findingViews(),
                if (_result == null)
                  OverflowBar(alignment: MainAxisAlignment.end, children: [
                    TextButton(onPressed: _busy ? null : _reject, child: const Text('Tolak')),
                    TextButton(
                        onPressed: _busy ? null : () => setState(() => _edit = true),
                        child: const Text('Edit')),
                    FilledButton(onPressed: _busy ? null : _approve, child: const Text('Setujui')),
                  ]),
              ],
            ],
            if (_result != null) SelectableText('Hasil:\n$_result'),
          ],
        ),
      ),
    );
  }
}
