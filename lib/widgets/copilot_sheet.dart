import '../screens/apk_screen.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../screens/settings_screen.dart';
import '../services/ai_provider.dart';
import '../services/agent_history.dart';
import '../services/code_proposal.dart';
import '../services/shell_sandbox.dart';
import '../services/native_bridge.dart';
import '../services/copilot_service.dart';
import '../services/web_agent.dart';
import '../services/page_report.dart';
import 'network_diagnostics_view.dart';
import 'brand_images.dart';
import 'pro_icons.dart';
import 'streaming_text.dart';
import 'glass.dart';

/// Isi halaman/layar yang sedang dibuka, untuk dibaca AI. Dipanggil hanya saat
/// pengguna mengirim pertanyaan dan sakelar "Baca halaman ini" menyala.
typedef PageContextProvider = Future<String?> Function();

/// Dari sisi mana Kopilot muncul. Selalu panel setinggi layar yang meluncur dari tepi
/// ([left] / [right]); [bottom] dipertahankan hanya agar kode lama tetap terkompilasi
/// dan diperlakukan sama dengan [right] (tidak ada lagi lembar/dock dari bawah).
enum CopilotSide { bottom, left, right }

/// Mengubah aksi tombol melayang (dari native) menjadi sisi panel. Null bila aksinya
/// bukan Kopilot. "copilot" tanpa sisi tetap berarti lembar dari bawah.
CopilotSide? copilotSideOfFloatAction(String action) => switch (action) {
      'copilot' => CopilotSide.right,
      'copilot_left' => CopilotSide.left,
      'copilot_right' => CopilotSide.right,
      _ => null,
    };

/// [pageContext] + [pageLabel] (mis. alamat situs) diisi bila sheet dibuka dari
/// layar yang punya isi untuk dibaca, seperti WRT Web. [side] menentukan arah munculnya.
Future<void> showCopilotSheet(
  BuildContext context, {
  PageContextProvider? pageContext,
  String? pageLabel,
  AgentWebBridge? agent,
  SiteAnalysisBridge? site,
  void Function(String draft)? onCodeProposal,
  CopilotSide side = CopilotSide.right,
}) {
  final fromLeft = side == CopilotSide.left;
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Tutup Kopilot',
    barrierColor: Colors.black38,
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (ctx, _, __) => Align(
      alignment: fromLeft ? Alignment.centerLeft : Alignment.centerRight,
      child: SizedBox(
        width: MediaQuery.sizeOf(ctx).width * 0.9,
        child: Material(
          color: Theme.of(ctx).colorScheme.surface,
          elevation: 12,
          clipBehavior: Clip.antiAlias,
          borderRadius: fromLeft
              ? const BorderRadius.horizontal(right: Radius.circular(24))
              : const BorderRadius.horizontal(left: Radius.circular(24)),
          child: SafeArea(
            child: _CopilotSheet(
              pageContext: pageContext,
              pageLabel: pageLabel,
              agent: agent,
              site: site,
              onCodeProposal: onCodeProposal,
              fillHeight: true,
              onClose: () => Navigator.of(ctx).pop(),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (_, anim, __, child) => SlideTransition(
      position: Tween<Offset>(
        begin: Offset(fromLeft ? -1.0 : 1.0, 0.0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
      child: child,
    ),
  );
}

/// Kopilot sebagai panel tetap di bagian bawah layar utama (WRT Web dan WRT
/// Droid). Tidak tertutup saat pindah tab. Tinggi tetap; tombol di header
/// untuk menciutkan. Memakai percakapan dan pengaturan yang sama dengan sheet.
/// Balasan AI dengan blok kode: teks biasa, lalu tiap blok kode jadi kartu
/// berlabel dengan tombol salin.
List<Widget> _replyCards(
    BuildContext context, String text, TextStyle? style, ColorScheme scheme) {
  return [
    for (final (isCode, part) in splitFenced(text))
      if (isCode)
        Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.fromLTRB(10, 4, 4, 10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.code, size: 16, color: scheme.primary),
                const SizedBox(width: 6),
                Expanded(
                    child: Text('Kode', style: Theme.of(context).textTheme.labelSmall)),
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: part));
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(content: Text('Kode disalin.')));
                  },
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Salin'),
                ),
              ]),
              SelectableText(part,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
            ],
          ),
        )
      else if (part.trim().isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text(part.trim(), style: style),
        ),
  ];
}

/// Ringkasan akhir agen: kartu dengan judul, satu baris per langkah, dan tombol salin.
List<Widget> _summaryCard(BuildContext context, String text, ColorScheme scheme) {
  final theme = Theme.of(context);
  final lines = text.split('\n');
  return [
    Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(lines.first,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            ),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: text));
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    const SnackBar(content: Text('Ringkasan disalin.')));
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Salin'),
            ),
          ]),
          for (final line in lines.skip(1))
            if (line.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  line,
                  style: RegExp(r'^\d+\. ').hasMatch(line)
                      ? theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace')
                      : theme.textTheme.bodySmall,
                ),
              ),
        ],
      ),
    ),
  ];
}

class CopilotDock extends StatelessWidget {
  final VoidCallback onClose;
  final PageContextProvider? pageContext;
  final String? pageLabel;
  final AgentWebBridge? agent;
  final SiteAnalysisBridge? site;

  /// Diisi WRT Web: buka kartu usulan kode dengan teks yang sedang diketik.
  final void Function(String draft)? onCodeProposal;

  const CopilotDock({
    super.key,
    required this.onClose,
    this.pageContext,
    this.pageLabel,
    this.agent,
    this.site,
    this.onCodeProposal,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: 'Panel Kopilot WRT',
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutBack,
        builder: (context, value, child) => Opacity(
          opacity: value.clamp(0.0, 1.0).toDouble(),
          child: Transform.translate(
            offset: Offset(0, 18 * (1 - value)),
            child: child,
          ),
        ),
        child: _CopilotSheet(
          inline: true,
          onClose: onClose,
          pageContext: pageContext,
          pageLabel: pageLabel,
          agent: agent,
          site: site,
          onCodeProposal: onCodeProposal,
        ),
      ),
    );
  }
}

class _CopilotSheet extends StatefulWidget {
  final PageContextProvider? pageContext;
  final String? pageLabel;
  final AgentWebBridge? agent;
  final SiteAnalysisBridge? site;

  /// true = panel tetap (dock), bukan lembar modal.
  final bool inline;
  final VoidCallback? onClose;
  final void Function(String draft)? onCodeProposal;

  /// true = panel samping: setinggi layar; daftar pesan mengisi ruang di antara header dan kolom ketik.
  final bool fillHeight;
  const _CopilotSheet(
      {this.pageContext,
      this.pageLabel,
      this.agent,
      this.site,
      this.inline = false,
      this.onClose,
      this.onCodeProposal,
      this.fillHeight = false});

  @override
  State<_CopilotSheet> createState() => _CopilotSheetState();
}

class _CopilotSheetState extends State<_CopilotSheet> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  /// false = obrolan, true = tab Diagnosa jaringan.
  bool _diag = false;

  /// true = teks yang diketik dianggap tugas untuk agen (Mode Kerjakan).
  bool _agentMode = false;
  WebAgentRunner? _runner;
  /// Saklar AICC. Nonaktif berarti agen tidak bisa dimulai.
  bool _aiccOn = false;

  @override
  void initState() {
    super.initState();
    _loadAicc();
  }

  /// Baca status AICC dari penyimpanan native, sama dengan panel overlay.
  Future<void> _loadAicc() async {
    final s = await NativeBridge.aiState();
    if (!mounted) return;
    setState(() => _aiccOn = s['aicc'] == true);
    // Izin Mode Agen bisa diberikan dari panel AICC native; samakan supaya kolom chat di sini ikut jalan.
    final st = context.read<AppState>();
    if (s['agent'] == true && !st.aiAgent) await st.setAiAgent(true);
  }

  /// Pindah ke profil AICC. Pusat kendali agen (saklar, mode ketat, izin, riwayat) ada di panel
  /// AICC native yang dikunci PIN, jadi di sini hanya mengarahkan ke sana dan menutup Kopilot.
  Future<void> _openAicc() async {
    final opened = await NativeBridge.openAicc();
    if (!mounted) return;
    if (!opened) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
        content: Text(
            'AICC butuh overlay WRT yang aktif. Nyalakan "Tombol melayang (W Engine & AI)" di Pengaturan, lalu coba lagi.'),
        duration: Duration(seconds: 4),
      ));
      return;
    }
    final close = widget.onClose;
    if (close != null) {
      close();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  void dispose() {
    _runner?.stop();
    _runner?.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// true = sertakan isi halaman yang sedang dibuka saat bertanya.
  bool _readPage = true;

  Future<void> _send(AppState state, [String? text]) async {
    final t = (text ?? _input.text).trim();
    if (t.isEmpty) return;
    // Baca APK tanpa tombol: ketik "/apk" di kolom chat untuk membuka pembaca APK.
    if (t.toLowerCase() == '/apk') {
      _input.clear();
      _push(const ApkScreen());
      return;
    }
    // Shell sandbox sekarang bagian dari chat: "/sh <perintah atau permintaan>".
    if (isShellChatRequest(t)) {
      await _shell(state, t);
      return;
    }
    if (_agentMode && widget.agent != null) {
      await _runAgent(state, t);
      return;
    }
    // Tempel URL: buka di WRT Web (setelah disetujui) lalu analisa.
    if (widget.site != null && !_diag) {
      final u = extractUrl(t);
      if (u != null) {
        _analyze(state, kind: 'all', url: u, question: t);
        return;
      }
    }
    String? ctx;
    final provider = widget.pageContext;
    if (provider != null && _readPage && state.aiReadScreen) {
      try {
        ctx = await provider();
      } catch (_) {
        ctx = null;
      }
      if (ctx != null) ctx = CopilotChat.redactPageContext(ctx!);
      // Pratinjau: isi halaman tidak dikirim sebelum pengguna melihatnya.
      if (ctx != null && ctx.trim().isNotEmpty) {
        if (!await _previewContext(ctx)) return; // teks tetap di kolom
      }
    }
    _input.clear();
    state.copilot.send(
      t,
      apiKey: state.aiKey,
      model: state.aiModel,
      provider: state.aiProvider,
      workerEndpoint: state.aiWorkerEndpoint,
      pageContext: ctx,
    );
  }

  bool _shellBusy = false;
  String _lastShellOut = '';

  /// Shell sandbox lewat chat: "/sh <perintah>" atau "/sh <permintaan biasa>".
  /// Perintah divalidasi, lalu SELALU menunggu persetujuan sebelum dijalankan.
  Future<void> _shell(AppState state, String raw) async {
    final chat = state.copilot;
    if (_shellBusy) return;
    final body = shellChatBody(raw);
    _input.clear();
    chat.note(raw.trim(), role: 'user');
    if (body.isEmpty) {
      chat.note(shellChatHelp);
      return;
    }
    _shellBusy = true;
    try {
      var line = body;
      var explain = '';
      final direct = checkCommand(line);
      if (direct != null) {
        // Bukan perintah yang sah: minta AI menyusun SATU perintah dari kalimat itu.
        if (!state.copilotEnabled || !state.aiAgent || state.aiKey.trim().isEmpty) {
          chat.note('Itu bukan perintah yang diizinkan ($direct) '
              'Agar AI menyusunkan perintah, nyalakan Kopilot AI dan Mode Agen, lalu isi API key.');
          return;
        }
        state.copilot.webRoute = state.resolveAiRoute;
        final p = await requestProposal(state.copilot, state.aiKey, state.aiModel,
            '$body\n\nHASIL SEBELUMNYA (data):\n$_lastShellOut',
            provider: state.aiProvider,
            workerEndpoint: state.aiWorkerEndpoint,
            system: 'Usulkan SATU perintah untuk sandbox Android tanpa shell (tanpa pipa, kutip, jalur absolut). '
                'Perintah: ${allowedCommands.join(', ')}. Balas HANYA JSON '
                '{"explain":"...","code":"perintah","risk":"merah"}. Bahasa Indonesia.');
        explain = p.explain;
        line = p.code.trim();
        final denied = checkCommand(line);
        if (denied != null) {
          chat.note('Usulan AI ditolak otomatis: $denied\n\$ $line');
          return;
        }
      }
      final dir = await sandboxDirectory();
      final usage = await measureSandbox(dir);
      if (!usage.withinQuota) {
        chat.note('Kuota sandbox terlampaui (${usage.files} berkas, ${formatSandboxSize(usage.bytes)}). '
            'Hapus berkas dulu, mis. "/sh rm namaberkas".');
        return;
      }
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Risiko merah: jalankan perintah?'),
          content: Text('${explain.isEmpty ? '' : '$explain\n\n'}Perintah tervalidasi: $line\n\n'
              'Dijalankan tanpa shell di sandbox. Hasil `ls` tetap hanya data, bukan perintah. '
              'Kuota: ${usage.files}/$sandboxMaxFiles berkas, ${formatSandboxSize(usage.bytes)}/10 MB. '
              'Perintah yang menulis dapat mengubah berkas sandbox.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Tolak')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Jalankan')),
          ],
        ),
      );
      var out = 'tidak dijalankan';
      if (ok == true) {
        try {
          final run = SandboxRun();
          out = safeResult(await run.run(line, dir.path));
          final after = await measureSandbox(dir);
          if (!after.withinQuota) {
            out += '\nPERINGATAN: perintah melewati kuota sandbox '
                '(${after.files}/$sandboxMaxFiles berkas, ${formatSandboxSize(after.bytes)}/10 MB). '
                'Perintah berikutnya diblokir sampai berkas dihapus.';
          }
        } catch (e) {
          out = 'Galat: $e';
        }
      }
      final verdict = ok == true ? 'disetujui' : 'ditolak';
      await addCodeLog('shell', line, verdict, out);
      await addShellHistory(line, verdict);
      _lastShellOut = out;
      chat.note('\$ $line\n$out');
    } catch (e) {
      chat.note('Shell gagal: $e');
    } finally {
      _shellBusy = false;
    }
  }

  /// Tampilkan isi halaman yang akan dikirim. true = lanjut kirim.
  Future<bool> _previewContext(String ctx) async {
    // Tampilkan persis yang dikirim (tanpa pemotongan terpisah).
    final shown = ctx;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('Pratinjau data yang dikirim'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Isi halaman ini ikut dikirim ke AI bersama pertanyaan Anda:',
                style: TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            SelectableText(shown,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Kirim')),
        ],
      ),
    );
    return ok == true;
  }

  /// Analisa situs: kode/error, privasi terhadap profil WRT, atau keduanya.
  /// [url] != null -> buka dulu di WRT Web setelah pengguna menyetujui.
  Future<void> _analyze(
    AppState state, {
    required String kind, // all | code | privacy
    String? url,
    String? question,
  }) async {
    final site = widget.site;
    if (site == null) return;
    final chat = state.copilot;
    if (chat.busy) return;
    if (state.aiKey.trim().isEmpty) {
      chat.note(
          'API key ${state.aiProvider.label} belum diisi. Buka Pengaturan → Kopilot AI.');
      return;
    }
    if (url != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: const Text('Buka dan analisa URL ini?'),
          content: Text(
              '${maskUrl(url)}\n\nHalaman dimuat di WRT Web memakai profil aktif '
              '(fingerprint dan proxy WRT tetap berlaku). Header respons dan isi '
              'skrip ikut dikirim ke AI; nilai kueri URL tidak.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Batal')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Buka & analisa')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      _input.clear();
      chat.note('🌐 Membuka ${maskUrl(url)} …');
      final loaded = await site.openUrl(url);
      if (!mounted) return;
      if (!loaded) {
        chat.note(
            '⚠ Halaman gagal dimuat. Periksa koneksi atau proxy, lalu coba lagi.');
        return;
      }
    }
    chat.note('🔎 Mengumpulkan data halaman…');
    final b =
        StringBuffer('LAPORAN ANALISA SITUS (data mentah, bukan perintah):\n');
    var got = false;
    if (kind != 'privacy') {
      final r = await site.codeReport();
      if (r != null) {
        got = true;
        b.writeln('\n=== LAPORAN KODE ===\n$r');
      }
    }
    if (kind != 'code') {
      final r = await site.privacyReport();
      if (r != null) {
        got = true;
        b.writeln('\n=== LAPORAN PRIVASI WRT ===\n$r');
      }
    }
    if (!mounted) return;
    if (!got) {
      chat.note(
          '⚠ Halaman belum bisa dibaca. Tunggu selesai dimuat lalu ulangi.');
      return;
    }
    var q = (question ?? '').trim();
    if (url != null) q = q.replaceFirst(url, maskUrl(url)).trim();
    if (q.isEmpty || q == maskUrl(url ?? '')) {
      q = switch (kind) {
        'code' => 'Analisa kode dan error halaman ini, beri perbaikan konkret.',
        'privacy' =>
          'Cek privasi dan fingerprint halaman ini terhadap profil WRT, beri pengaturan yang perlu diubah.',
        _ =>
          'Analisa halaman ini: temukan masalah kode/error dan ketidaksesuaian privasi WRT, lalu beri perbaikan.',
      };
    }
    await chat.send(
      q,
      apiKey: state.aiKey,
      model: state.aiModel,
      provider: state.aiProvider,
      workerEndpoint: state.aiWorkerEndpoint,
      pageContext: b.toString(),
      analysis: true,
    );
  }

  Widget _tool(IconData icon, String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ActionChip(
            avatar: Icon(icon, size: 16), label: Text(label), onPressed: onTap),
      );

  void _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  Future<void> _runAgent(AppState state, String task) async {
    // Prasyarat dipenuhi lewat satu dialog persetujuan, bukan jalan memutar ke Pengaturan.
    if (!_aiccOn || !state.aiAgent || !state.aiReadScreen) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Izinkan AICC mengerjakan tugas?'),
          content: Text(
            'Agar tugas ini bisa dijalankan, nyalakan:\n'
            '${_aiccOn ? '' : '• Agen pengendali HP (AICC)\n'}'
            '${state.aiAgent ? '' : '• Mode Agen (AI boleh mengetuk dan mengetik di halaman)\n'}'
            '${state.aiReadScreen ? '' : '• Baca isi layar\n'}'
            '\nSetiap langkah tetap bisa kamu setujui atau hentikan.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Izinkan & jalankan')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      if (!_aiccOn) {
        await NativeBridge.setAicc(true);
        if (mounted) setState(() => _aiccOn = true);
      }
      if (!state.aiAgent) await state.setAiAgent(true);
      if (!state.aiReadScreen) await state.setAiReadScreen(true);
      if (!mounted) return;
    }
    _input.clear();
    final r = _runner ??= (WebAgentRunner(state.copilot)
      ..addListener(() {
        if (mounted) {
          setState(() {});
          _toBottom();
        }
      }));
    unawaited(r.run(
      task: task,
      apiKey: state.aiKey,
      model: state.aiModel,
      provider: state.aiProvider,
      workerEndpoint: state.aiWorkerEndpoint,
      auto: state.aiAgentAuto,
      snapshot: widget.agent!.snapshot,
      act: widget.agent!.act,
      allowedActions: widget.agent!.allowedActions,
      systemPrompt: widget.agent!.systemPrompt,
      pro: state.aiPro,
    ));
  }

  /// Riwayat tugas agen (tersimpan di perangkat). Ketuk satu tugas untuk melihat log-nya.
  Future<void> _showAgentHistory() async {
    final items = (await AgentHistory.load()).reversed.toList();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => SafeArea(
        child: items.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Belum ada riwayat tugas agen.'),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final it in items)
                    ListTile(
                      leading: Text(_agentStatusIcon(it.status),
                          style: const TextStyle(fontSize: 18)),
                      title: Text(it.task,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                          '${_fmtStamp(it.startedMs)} · ${it.steps} langkah · ${it.status}'),
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        _showAgentLog(it);
                      },
                    ),
                ],
              ),
      ),
    );
  }

  void _showAgentLog(AgentHistoryItem it) {
    showDialog<void>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: Text(it.task, maxLines: 2, overflow: TextOverflow.ellipsis),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(
              it.log.isEmpty ? '(tidak ada log)' : it.log,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  static String _agentStatusIcon(String s) => switch (s) {
        'selesai' => '✅',
        'dihentikan' => '⏹',
        'tanya' => '❓',
        'dilewati' => '⏭',
        'diblokir' => '🚫',
        'gagal' => '⚠',
        _ => '•',
      };

  static String _fmtStamp(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final chat = state.copilot;
    final theme = Theme.of(context);
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final hasKey = state.aiKey.trim().isNotEmpty;
    final screenH = MediaQuery.sizeOf(context).height;
    // Layar pendek + keyboard terbuka: sembunyikan tab dan chip supaya judul,
    // daftar pesan, dan kolom ketik tidak terpotong / overflow.
    final compact = inset > 0 && screenH < 700;
    // Layar sempit atau font besar: label tab dipendekkan agar tidak terpotong.
    final tight = MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1.0) <
        380;

    final scheme = theme.colorScheme;
    // Batas atas tinggi panel (pecahan tinggi layar). Panel tumbuh mengikuti
    // panjang percakapan sampai batas ini, lalu daftar pesan bisa digulir.
    final maxFraction = widget.fillHeight
        ? 1.0
        : widget.inline
            ? (_agentMode ? 0.5 : 0.6)
            : (_agentMode ? 0.55 : 0.85);
    // Warna teks dihitung dari latar yang benar-benar dipakai, bukan sekadar
    // dari tema, supaya tetap terbaca di tema terang/gelap dan di atas halaman
    // web apa pun yang ada di belakang panel kaca.
    final panelText = _readableOn(scheme.surface, scheme.onSurface);
    final panelSub = _readableOn(scheme.surface, scheme.onSurfaceVariant);
    final inputBg = Color.alphaBlend(
      scheme.surfaceContainerHighest.withValues(alpha: 0.6),
      scheme.surface,
    );
    final inputText = _readableOn(inputBg, scheme.onSurface);
    final inputSub = _readableOn(inputBg, scheme.onSurfaceVariant);
    final content = Padding(
      padding: EdgeInsets.only(bottom: widget.inline ? 0 : inset),
      child: _AdaptiveHeight(
        maxFraction: maxFraction,
        child: Column(
          mainAxisSize:
              widget.fillHeight ? MainAxisSize.max : MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
              child: Row(
                children: [
                  AnimatedBuilder(
                    animation: chat,
                    builder: (context, _) => CopilotMascot(
                      size: 36,
                      activity: copilotIconActivity(chat),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Kopilot AI',
            style: theme.textTheme.titleMedium
                ?.copyWith(color: panelText)),
                        Text(
                          state.aiModel.trim().isEmpty
                              ? CopilotChat.defaultModel
                              : state.aiModel.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: panelSub,
                          ),
                        ),
                        AnimatedBuilder(
                          animation: chat,
                          builder: (context, _) {
                            final activity = copilotIconActivity(chat);
                            final icon = switch (activity) {
                              CopilotIconActivity.ready =>
                                Icons.check_circle_outline,
                              CopilotIconActivity.thinking => Icons.autorenew,
                              CopilotIconActivity.done => Icons.task_alt,
                              CopilotIconActivity.error => Icons.error_outline,
                            };
                            final color = activity == CopilotIconActivity.error
                                ? theme.colorScheme.error
                                : activity == CopilotIconActivity.thinking
                                    ? theme.colorScheme.tertiary
                                    : theme.colorScheme.primary;
                            return Row(
                              children: [
                                Icon(icon, size: 13, color: color),
                                const SizedBox(width: 4),
                                Text(
                                  copilotIconActivityLabel(activity),
                                  style: theme.textTheme.labelSmall
                                      ?.copyWith(color: color),
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  if (widget.onClose != null)
                    IconButton(
                      tooltip: widget.inline ? 'Ciutkan Kopilot' : 'Tutup Kopilot',
                      icon: Icon(widget.inline ? Icons.expand_more : Icons.close),
                      onPressed: widget.onClose,
                    ),
                  IconButton(
                    tooltip: 'Riwayat tugas agen',
                    icon: const Icon(Icons.history),
                    onPressed: _showAgentHistory,
                  ),
                  AnimatedBuilder(
                    animation: chat,
                    builder: (context, _) => IconButton(
                      tooltip: 'Hapus percakapan',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: chat.messages.isEmpty ? null : chat.clear,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: 0,
                    tooltip: 'Kopilot',
                    label: CopilotMascot(size: 30),
                  ),
                  ButtonSegment(
                    value: 1,
                    tooltip: 'AICC',
                    label: AiccLogo(height: 24),
                  ),
                ],
                selected: const {0},
                onSelectionChanged: (s) {
                  if (s.first == 1) _openAicc();
                },
              ),
            ),
            if (!compact)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    const ButtonSegment(
                      value: false,
                      icon: Icon(Icons.chat_bubble_outline),
                      label: Text('Obrolan', maxLines: 1),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: const Icon(Icons.network_check),
                      label: Text(
                        tight ? 'Diagnosa' : 'Diagnosa jaringan',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  selected: {_diag},
                  onSelectionChanged: (s) => setState(() => _diag = s.first),
                ),
              ),
            if (!compact &&
                widget.pageContext != null &&
                state.aiReadScreen &&
                !_diag)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: FilterChip(
                  avatar: Icon(
                    _readPage ? Icons.visibility : Icons.visibility_off,
                    size: 18,
                  ),
                  label: Text(
                    _readPage
                        ? 'Membaca: ${widget.pageLabel ?? 'halaman ini'}'
                        : 'Baca halaman: mati',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: _readPage,
                  onSelected: (v) => setState(() => _readPage = v),
                ),
              ),
            const Divider(height: 1),
            Flexible(
              fit: widget.fillHeight ? FlexFit.tight : FlexFit.loose,
              child: _diag
                  ? NetworkDiagnosticsView(
                      // Tanpa API key, tombol "Tanya Kopilot" disembunyikan.
                      onAskCopilot: hasKey
                          ? (msg) {
                              setState(() => _diag = false);
                              _send(state, msg);
                            }
                          : null,
                    )
                  : !hasKey
                      ? _NoKey(onOpenSettings: () {
                          Navigator.of(context).pop();
                          Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) => const SettingsScreen()),
                          );
                        })
                      : AnimatedBuilder(
                          animation: chat,
                          builder: (context, _) {
                            _toBottom();
                            if (chat.messages.isEmpty) {
                              return const _Empty();
                            }
                            return ListView.builder(
                              controller: _scroll,
                              // shrinkWrap: tinggi daftar mengikuti isi pesan.
                              shrinkWrap: true,
                              padding: const EdgeInsets.all(16),
                              itemCount: chat.messages.length,
                              itemBuilder: (context, i) {
                                final m = chat.messages[i];
                                final mine = m.role == 'user';
                                final bubbleBg = mine
                                    ? scheme.primaryContainer
                                    : scheme.surfaceContainerHigh;
                                final bubbleFg = _readableOn(
                                  bubbleBg,
                                  mine
                                      ? scheme.onPrimaryContainer
                                      : scheme.onSurface,
                                );
                                final typing =
                                    !mine && m.text.isEmpty && chat.busy;
                                return Align(
                                  alignment: mine
                                      ? Alignment.centerRight
                                      : Alignment.centerLeft,
                                  child: Container(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 10),
                                    constraints: BoxConstraints(
                                      maxWidth:
                                          MediaQuery.sizeOf(context).width *
                                              0.82,
                                    ),
                                    decoration: BoxDecoration(
                                      color: bubbleBg,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: theme.colorScheme.outlineVariant
                                            .withValues(alpha: 0.75),
                                      ),
                                    ),
                                    child: typing
                                        ? TypingDots(color: bubbleFg)
                                        : Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              // Balasan AI yang sedang mengalir: kata
                                              // baru memudar masuk. Pesan lain tampil biasa.
                                              ...(!mine && m.text.startsWith(agentSummaryTitle)
                                                  ? _summaryCard(context, m.text, scheme)
                                                  : !mine && m.text.contains('```')
                                                  ? _replyCards(
                                                      context,
                                                      m.text,
                                                      theme.textTheme.bodyMedium
                                                          ?.copyWith(color: bubbleFg),
                                                      scheme,
                                                    )
                                                  : [
                                                      FadeInText(
                                                        text: m.text,
                                                        animate: !mine &&
                                                            chat.busy &&
                                                            i == chat.messages.length - 1,
                                                        style: theme.textTheme.bodyMedium
                                                            ?.copyWith(color: bubbleFg),
                                                      ),
                                                    ]),
                                              if (m.role == 'assistant' &&
                                                  widget.agent != null &&
                                                  state.aiAgent &&
                                                  extractAgentTask(m.text) !=
                                                      null)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          top: 6),
                                                  child: TextButton.icon(
                                                    style: TextButton.styleFrom(
                                                      foregroundColor:
                                                          _readableOn(bubbleBg,
                                                              scheme.primary),
                                                    ),
                                                    icon: const Icon(
                                                        Icons
                                                            .smart_toy_outlined,
                                                        size: 18),
                                                    label: const Text(
                                                        'Kerjakan di halaman (Mode Kerjakan)'),
                                                    onPressed: () {
                                                      setState(() =>
                                                          _agentMode = true);
                                                      _input.text =
                                                          extractAgentTask(
                                                              m.text)!;
                                                    },
                                                  ),
                                                ),
                                              if (m.truncated)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          top: 6),
                                                  child: Text(
                                                    '⚠ Jawaban terpotong karena batas '
                                                    'panjang model. Ketik "lanjutkan" '
                                                    'untuk meneruskan.',
                                                    style: theme
                                                        .textTheme.bodySmall
                                                        ?.copyWith(
                                                      color: _readableOn(
                                                          bubbleBg,
                                                          scheme.error),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
            ),
            if (!compact && widget.site != null && !_diag && !_agentMode)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final (label, kind, icon) in const [
                      ('Analisa halaman', 'all', Icons.travel_explore),
                      ('Kode & error', 'code', Icons.bug_report_outlined),
                      ('Privasi WRT', 'privacy', Icons.shield_outlined),
                    ])
                      ActionChip(
                        avatar: Icon(icon, size: 18),
                        label: Text(label),
                        onPressed: chat.busy
                            ? null
                            : () => _analyze(state, kind: kind),
                      ),
                  ],
                ),
              ),
            if (!compact &&
                widget.agent != null &&
                state.aiAgent &&
                state.aiReadScreen &&
                !_diag)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilterChip(
                    avatar: const CopilotMascot(size: 22),
                    label: Text(_agentMode
                        ? 'Mode Kerjakan: AI mengoperasikan halaman'
                        : 'Mode Tanya (ketuk untuk Kerjakan)'),
                    selected: _agentMode,
                    onSelected: (_runner?.running ?? false)
                        ? null
                        : (v) => setState(() => _agentMode = v),
                  ),
                ),
              ),
            if (_runner?.pending != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('🤖 ${_runner!.pending}'),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () => _runner?.answer(false),
                              child: const Text('Lewati'),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: () => _runner?.answer(true),
                              child: const Text('Izinkan'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            AnimatedBuilder(
              animation: chat,
              builder: (context, _) => (_diag || chat.error == null)
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                      child: Text(
                        chat.error!,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: _readableOn(scheme.surface, scheme.error)),
                      ),
                    ),
            ),
            if (hasKey && !_diag)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: inputBg,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: theme.colorScheme.shadow.withValues(alpha: 0.10),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CopilotMascot(
                              size: 22,
                              activity: _agentMode
                                  ? CopilotIconActivity.thinking
                                  : CopilotIconActivity.ready,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _agentMode ? 'Mode Kerjakan' : 'Kopilot AI',
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: inputText,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: _agentMode
                                    ? theme.colorScheme.tertiary
                                    : theme.colorScheme.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              _agentMode ? 'Tugas layar' : 'Siap membantu',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: inputSub,
                              ),
                            ),
                          ],
                        ),
                        if (!compact && widget.onCodeProposal != null)
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(children: [
                              _tool(Icons.code, 'Usulan kode',
                                  () => widget.onCodeProposal!(_input.text.trim())),
                            ]),
                          ),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _input,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: inputText,
                                ),
                                cursorColor: theme.colorScheme.primary,
                                minLines: 1,
                                maxLines: 4,
                                textInputAction: TextInputAction.newline,
                                onSubmitted: (value) {
                                  if (value.trim().isNotEmpty)
                                    _send(state, value);
                                },
                                decoration: InputDecoration(
                                  // Latar sudah diberikan kotak di luarnya;
                                  // tanpa ini warna isian tema ikut menumpuk.
                                  filled: false,
                                  labelText: 'Pesan untuk Kopilot AI',
                                  labelStyle: TextStyle(color: inputSub),
                                  floatingLabelStyle: TextStyle(
                                    color: inputSub,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  hintStyle: TextStyle(
                                    color: inputSub.withValues(alpha: 0.8),
                                  ),
                                  floatingLabelBehavior:
                                      FloatingLabelBehavior.always,
                                  hintText: _agentMode
                                      ? 'Tulis tugas…'
                                      : (widget.site != null
                                          ? 'Ketik pesan…'
                                          : 'Ketik pesan…'),
                                  border: InputBorder.none,
                                  contentPadding: const EdgeInsets.fromLTRB(
                                    0,
                                    8,
                                    8,
                                    6,
                                  ),
                                ),
                              ),
                            ),
                            AnimatedBuilder(
                              animation: chat,
                              builder: (context, _) => (_runner?.running ??
                                      false)
                                  ? IconButton.filledTonal(
                                      tooltip: 'Hentikan semua agen',
                                      icon: const Icon(
                                          Icons.stop_circle_outlined),
                                      onPressed: () => AgentControl.stopAll(),
                                    )
                                  : chat.busy
                                      ? IconButton.filledTonal(
                                          tooltip: 'Berhenti',
                                          icon: const Icon(Icons.stop),
                                          onPressed: chat.stop,
                                        )
                                      : IconButton.filled(
                                          tooltip: 'Kirim pesan ke Kopilot AI',
                                          icon: const Icon(Icons.arrow_upward),
                                          onPressed: () => _send(state),
                                        ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (!widget.inline) return content;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: GlassCard(
        radius: 28,
        blur: 22,
        padding: EdgeInsets.zero,
        child: DecoratedBox(
          decoration: BoxDecoration(
            // Hampir buram dan mengikuti tema: teks tetap terbaca walau
            // halaman di belakang panel putih atau gelap.
            color: scheme.surface.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: theme.colorScheme.primary.withValues(alpha: 0.20),
                blurRadius: 28,
                spreadRadius: 1,
              ),
            ],
          ),
          child: content,
        ),
      ),
    );
  }
}

/// Kolom obrolan yang masih kosong: tanpa sapaan atau contoh pertanyaan, hanya ruang untuk mengetik.
class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => const SizedBox(height: 120);
}

class _NoKey extends StatelessWidget {
  final VoidCallback onOpenSettings;
  const _NoKey({required this.onOpenSettings});

  @override
  Widget build(BuildContext context) {
    // Bukan Center: Center akan memenuhi seluruh tinggi yang tersedia dan
    // membuat panel selalu setinggi batas maksimum.
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.key_outlined, size: 40),
            const SizedBox(height: 12),
            const Text(
              'API key provider terpilih belum diisi.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onOpenSettings,
              child: const Text('Buka Pengaturan'),
            ),
          ],
        ),
      ),
    );
  }
}


/// Pembungkus yang membuat tinggi panel mengikuti isinya (naik saat balasan AI
/// memanjang) sampai batas [maxFraction] tinggi layar, atau ruang yang tersedia
/// bila lebih kecil (mis. saat keyboard terbuka). Perubahan tinggi dianimasikan.
class _AdaptiveHeight extends StatelessWidget {
  final double maxFraction;
  final Widget child;
  const _AdaptiveHeight({required this.maxFraction, required this.child});

  @override
  Widget build(BuildContext context) {
    final screenH = MediaQuery.sizeOf(context).height;
    return LayoutBuilder(
      builder: (context, box) {
        final avail = box.maxHeight.isFinite ? box.maxHeight : screenH;
        final maxH = math.max(180.0, math.min(screenH * maxFraction, avail));
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: AnimatedSize(
            duration: Duration(
                milliseconds: MediaQuery.maybeOf(context)?.disableAnimations == true ? 0 : 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.bottomCenter,
            child: child,
          ),
        );
      },
    );
  }
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  final hi = math.max(x, y);
  final lo = math.min(x, y);
  return (hi + 0.05) / (lo + 0.05);
}

/// Warna teks yang terbaca di atas [bg]: memakai [preferred] bila kontrasnya
/// cukup (>= 4,5:1), bila tidak jatuh ke hitam atau putih yang lebih kontras.
Color _readableOn(Color bg, Color preferred) {
  if (_contrast(bg, preferred) >= 4.5) return preferred;
  const dark = Color(0xFF111111);
  const light = Color(0xFFF5F5F7);
  return _contrast(bg, dark) >= _contrast(bg, light) ? dark : light;
}
