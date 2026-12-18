
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/url_history.dart';
import '../providers/app_state.dart';
import '../utils/omnibox.dart';
import '../utils/url_policy.dart';
import '../services/session_status.dart';
import '../widgets/mood.dart';
import '../widgets/wire_globe.dart';
import '../widgets/profile_summary.dart';
import 'webview_screen.dart';
import '../widgets/mock_location_badge.dart';

/// Fitur WRT Web: paste URL → Cari/Jalankan → sistem profil + fingerprint di WebView.
class WebModeScreen extends StatefulWidget {
  const WebModeScreen({super.key});

  @override
  State<WebModeScreen> createState() => _WebModeScreenState();
}

class _WebModeScreenState extends State<WebModeScreen> {
  final _urlController = TextEditingController();
  final _urlFocus = FocusNode();
  bool _showSuggestions = false;

  /// Saran yang baru digeser-hapus: disembunyikan seketika (Dismissible harus langsung lepas dari
  /// pohon widget) sebelum penghapusan di penyimpanan selesai.
  final _hidden = <String>{};

  @override
  void initState() {
    super.initState();
    _urlFocus.addListener(() {
      setState(() => _showSuggestions = _urlFocus.hasFocus);
      // Seperti omnibox: fokus memilih seluruh isian supaya mudah ditimpa.
      if (_urlFocus.hasFocus && _urlController.text.isNotEmpty) {
        _urlController.selection =
            TextSelection(baseOffset: 0, extentOffset: _urlController.text.length);
      }
    });
  }

  @override
  void dispose() {
    _urlController.dispose();
    _urlFocus.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    // Clipboard dibaca hanya saat ikon tempel diketuk, lalu dibersihkan dari teks sekitar dan pelacak.
    final t = data?.text == null ? null : Omnibox.cleanPasted(data!.text!);
    if (t != null && t.isNotEmpty) {
      setState(() => _urlController.value = TextEditingValue(
            text: t,
            selection: TextSelection.collapsed(offset: t.length),
          ));
    } else if (mounted) {
      context.read<AppState>().setStatus(
            'Belum ada yang disalin. Salin alamat atau kata kunci dulu, lalu ketuk ikon tempel lagi.',
          );
    }
  }

  Future<void> _runUrl([String? override]) async {
    final state = context.read<AppState>();
    final raw = (override ?? _urlController.text).trim();
    if (raw.isEmpty) {
      state.setStatus('Kolom masih kosong. Ketik alamat atau kata kunci, atau ketuk ikon tempel.');
      return;
    }
    final profile = state.activeProfile;
    if (profile == null) {
      state.setStatus('Belum ada profil aktif. Buat satu lewat Pengaturan, lalu coba lagi.');
      return;
    }
    // Lokasi & IP custom wajib: tanpa profil custom yang siap, situs tidak
    // dibuka (gagal tertutup), supaya situs tidak pernah melihat lokasi asli.
    if (!customProfileReady(state.deviceProfile)) {
      await showProfileRequired(
        context,
        title: 'Profil custom wajib',
        body: state.deviceProfile.isComplete
            ? 'Koordinat lokasi custom belum ditemukan. Simpan ulang lokasi '
                'di Setting profil, lalu buka situs lagi.'
            : 'WRT Web hanya membuka situs dengan lokasi dan IP custom. '
                'Isi nama HP, IP, lokasi, dan email di Setting profil dulu.',
      );
      return;
    }
    if (profile.proxy.isNotEmpty && !UrlPolicy.isValidProxy(profile.proxy)) {
      _snack('Proxy di profil salah tulis. Gunakan bentuk alamat:port, contoh 127.0.0.1:8080');
      return;
    }
    // Alamat dibuka langsung, selain itu dicari. Hasilnya tetap lewat UrlPolicy.normalize dan
    // semua pemeriksaan di atas, dan hanya dibuka di jendela WebView WRT (tanpa jaringan dari Dart).
    final target = Omnibox.resolve(
      raw,
      engine: SearchEngine.fromKey(state.searchEngine),
      language: profile.language,
    );
    if (target == null) {
      _snack('Isian tidak bisa dibuka. Ketik alamat seperti contoh.com atau kata kunci pencarian.');
      return;
    }
    final safe = target.url;
    _urlFocus.unfocus();
    setState(() => _showSuggestions = false);
    if (!mounted) return;

    // Notifikasi mengambang: jaringan + sistem aktif
    final shown = await SessionStatus.showFloating(
      mode: 'web',
      state: state,
      profile: profile,
    );
    if (!shown && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Izinkan "Tampil di atas aplikasi lain" agar panel status muncul, lalu tekan Buka situs lagi',
          ),
        ),
      );
    }

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WebViewScreen(
          url: safe,
          profile: profile,
          startDesktopMode: state.desktopModeDefault,
          clearCookiesOnStart: state.clearCookiesEachSession,
          // Lokasi custom profil; skenario aktif tetap menang (lihat WebViewScreen).
          location: state.deviceProfile.webLocation ?? state.activeLocation,
          onVisited: (url, title) => state.addHistory(url: url, title: title),
        ),
      ),
    );
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final pending = state.pendingSharedUrl;
    if (pending != null && pending.isNotEmpty) {
      state.consumePendingSharedUrl();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _urlController.text = pending);
        state.setStatus('Alamat dari aplikasi lain sudah terisi. Tekan Buka situs.');
      });
    }
    final suggestions =
        _showSuggestions
            ? state.urlSuggestions(_urlController.text).where((e) => !_hidden.contains(e.id)).toList()
            : <UrlHistoryEntry>[];
    final engine = SearchEngine.fromKey(state.searchEngine);
    final target = Omnibox.resolve(
      _urlController.text,
      engine: engine,
      language: state.activeProfile?.language ?? 'id-ID',
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 150),
      children: [
        // Mode banner (globe garis; busur menyala ke lokasi profil aktif)
        GlobeBanner(
          icon: Icons.language,
          title: 'WRT Web',
          body: 'Ketik alamat atau kata kunci, lalu tekan Enter. Profil Anda ikut aktif di jendela WRT.',
          background: theme.colorScheme.primaryContainer,
          accent: theme.colorScheme.primary,
          accent2: theme.colorScheme.tertiary,
          foreground: theme.colorScheme.onPrimaryContainer,
          // Hijau = IP aman, oranye = peringatan, merah = bocor/diblokir
          // (hasil Penjaga IP sesi terakhir).
          mood: moodFromGuard(state.lastGuardLevel),
          targetLat: (state.deviceProfile.webLocation ?? state.activeLocation)?.lat,
          targetLng: (state.deviceProfile.webLocation ?? state.activeLocation)?.lng,
        ),
        const SizedBox(height: 16),

        _OmniField(
          controller: _urlController,
          focusNode: _urlFocus,
          target: target,
          onChanged: () => setState(() {}),
          onPaste: _paste,
          onClear: () => setState(_urlController.clear),
          onGo: () => _runUrl(),
        ),
        if (suggestions.isNotEmpty || (_showSuggestions && target != null)) ...[
          const SizedBox(height: 6),
          _SuggestionPanel(
            query: _urlController.text,
            target: target,
            engine: engine,
            suggestions: suggestions,
            onRunTyped: () => _runUrl(),
            onOpen: (e) {
              _urlController.text = e.url;
              _runUrl(e.url);
            },
            onDelete: (e) {
              setState(() => _hidden.add(e.id));
              state.removeHistory(e.id);
            },
            onFill: (e) => setState(() {
              _urlController.value = TextEditingValue(
                text: e.url,
                selection: TextSelection.collapsed(offset: e.url.length),
              );
            }),
          ),
        ],
        // Satu baris kecil untuk memilih mesin pencari, bukan tombol tambahan di dalam kolom.
        Row(
          children: [
            Expanded(
              child: Text(
                'Pencarian dibuka di jendela WRT dengan profil Anda. Ketikan tidak dikirim ke server saran.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
            PopupMenuButton<SearchEngine>(
              tooltip: 'Pilih mesin pencari',
              initialValue: engine,
              onSelected: state.setSearchEngine,
              itemBuilder: (_) => [
                for (final e in SearchEngine.values)
                  PopupMenuItem(value: e, child: Text(e.label)),
              ],
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(engine.label, style: theme.textTheme.labelLarge),
                    const Icon(Icons.arrow_drop_down),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const MockLocationBadge(),
        const ProfileSummary(),
        const SizedBox(height: 4),
        if (state.statusMessage != null) ...[
          const SizedBox(height: 16),
          Text(
            state.statusMessage!,
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 12),
        Text(
          'Perlindungan ini hanya berlaku di jendela web milik WRT. Tidak berlaku di Chrome dan tidak mengubah aplikasi lain.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// Kolom pill bergaya omnibox: ikon kiri menunjukkan jenis isian (cari / https / http), ikon kanan
/// paling banyak dua (hapus + buka), dan hanya satu (tempel) saat kolom kosong. Salin ada di menu
/// tekan-lama bawaan sistem, jadi tidak perlu tombol sendiri.
class _OmniField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final OmniTarget? target;
  final VoidCallback onChanged;
  final VoidCallback onPaste;
  final VoidCallback onClear;
  final VoidCallback onGo;

  const _OmniField({
    required this.controller,
    required this.focusNode,
    required this.target,
    required this.onChanged,
    required this.onPaste,
    required this.onClear,
    required this.onGo,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final empty = controller.text.isEmpty;
    final t = target;
    final isSearch = empty || t == null || t.isSearch;
    final secure = t != null && !t.isSearch && t.url.startsWith('https://');
    final IconData lead = isSearch
        ? Icons.search
        : (secure ? Icons.lock_outline : Icons.lock_open_outlined);
    final Color leadColor = isSearch
        ? cs.onSurfaceVariant
        : (secure ? cs.primary : Colors.amber.shade800);
    final leadLabel = isSearch
        ? 'Pencarian'
        : (secure ? 'Alamat aman, https' : 'Peringatan: alamat tanpa enkripsi, http');
    final radius = BorderRadius.circular(28);
    return TextField(
      controller: controller,
      focusNode: focusNode,
      // Tipe teks biasa: keyboard "url" menyembunyikan spasi sehingga kata kunci tidak bisa diketik.
      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.go,
      autocorrect: false,
      enableSuggestions: false,
      // Keyboard tidak boleh belajar dari alamat dan kata kunci yang diketik.
      enableIMEPersonalizedLearning: false,
      maxLines: 1,
      onChanged: (_) => onChanged(),
      onSubmitted: (_) => onGo(),
      decoration: InputDecoration(
        hintText: 'Cari atau ketik alamat',
        filled: true,
        fillColor: cs.surfaceContainerHighest,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: cs.primary, width: 2),
        ),
        prefixIcon: Semantics(
          label: leadLabel,
          child: ExcludeSemantics(child: Icon(lead, color: leadColor)),
        ),
        suffixIcon: empty
            ? IconButton(
                icon: const Icon(Icons.content_paste),
                tooltip: 'Tempel dari salinan',
                onPressed: onPaste,
              )
            : Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Hapus isian',
                      onPressed: onClear,
                    ),
                    IconButton.filled(
                      icon: Icon(isSearch ? Icons.search : Icons.arrow_forward),
                      tooltip: isSearch ? 'Cari' : 'Buka situs',
                      onPressed: t == null ? null : onGo,
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// Daftar saran menempel di bawah kolom: baris pertama selalu aksi untuk isian saat ini
/// ("Buka contoh.com" atau "Cari ..."), lalu riwayat profil aktif dengan teks cocok dicetak tebal.
/// Ikon ↖ memasukkan saran ke kolom tanpa membukanya.
class _SuggestionPanel extends StatelessWidget {
  final String query;
  final OmniTarget? target;
  final SearchEngine engine;
  final List<UrlHistoryEntry> suggestions;
  final VoidCallback onRunTyped;
  final void Function(UrlHistoryEntry) onOpen;
  final void Function(UrlHistoryEntry) onFill;
  final void Function(UrlHistoryEntry) onDelete;

  const _SuggestionPanel({
    required this.query,
    required this.target,
    required this.engine,
    required this.suggestions,
    required this.onRunTyped,
    required this.onOpen,
    required this.onFill,
    required this.onDelete,
  });

  Widget _match(BuildContext context, String text, {TextStyle? style}) {
    final base = style ?? DefaultTextStyle.of(context).style;
    final q = query.trim();
    final i = q.isEmpty ? -1 : text.toLowerCase().indexOf(q.toLowerCase());
    if (i < 0) {
      return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    }
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: text.substring(0, i)),
        TextSpan(
          text: text.substring(i, i + q.length),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        TextSpan(text: text.substring(i + q.length)),
      ], style: base),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// Satu baris riwayat. Geser ke kiri atau kanan menghapusnya dari riwayat; favorit tidak bisa digeser
  /// supaya tidak terhapus tak sengaja (hapus lewat layar Riwayat). Pembaca layar mendapat aksi
  /// "Hapus dari riwayat" karena geser tidak terjangkau tanpa gestur.
  Widget _row(BuildContext context, UrlHistoryEntry e) {
    final theme = Theme.of(context);
    final tile = ListTile(
      minTileHeight: 56,
      leading: _Avatar(url: e.url, favorite: e.isFavorite),
      title: _match(context, e.title?.isNotEmpty == true ? e.title! : e.url),
      subtitle: _match(context, e.url, style: theme.textTheme.bodySmall),
      trailing: IconButton(
        icon: const Icon(Icons.north_west, size: 20),
        tooltip: 'Isi ke kolom',
        onPressed: () => onFill(e),
      ),
      onTap: () => onOpen(e),
    );
    if (e.isFavorite) return tile;
    Widget bg(Alignment a) => Container(
          color: theme.colorScheme.errorContainer,
          alignment: a,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Icon(Icons.delete_outline, color: theme.colorScheme.onErrorContainer),
        );
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Hapus dari riwayat'): () => onDelete(e),
      },
      child: Dismissible(
        key: ValueKey('saran-${e.id}'),
        background: bg(Alignment.centerLeft),
        secondaryBackground: bg(Alignment.centerRight),
        onDismissed: (_) => onDelete(e),
        child: Material(color: theme.colorScheme.surfaceContainerHighest, child: tile),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = target;
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 320),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: [
            if (t != null && query.trim().isNotEmpty)
              ListTile(
                leading: Icon(t.isSearch ? Icons.search : Icons.public),
                title: Text(
                  t.isSearch ? 'Cari "${t.display}"' : 'Buka ${t.display}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(t.isSearch ? 'di ${engine.label}' : 'langsung ke alamat'),
                onTap: onRunTyped,
              ),
            for (final e in suggestions) _row(context, e),
          ],
        ),
      ),
    );
  }
}

/// Avatar huruf awal domain. Sengaja bukan favicon: mengambil ikon dari internet akan keluar lewat
/// IP asli perangkat dan membocorkan situs yang dikunjungi.
class _Avatar extends StatelessWidget {
  final String url;
  final bool favorite;
  const _Avatar({required this.url, required this.favorite});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final host = (Uri.tryParse(url)?.host ?? '').replaceFirst(RegExp(r'^www\.'), '');
    final letter = host.isEmpty ? '?' : host[0].toUpperCase();
    return Semantics(
      label: favorite ? 'Favorit' : 'Riwayat',
      child: CircleAvatar(
        radius: 18,
        backgroundColor: cs.primaryContainer,
        foregroundColor: cs.onPrimaryContainer,
        child: favorite ? const Icon(Icons.star, size: 18) : Text(letter),
      ),
    );
  }
}
