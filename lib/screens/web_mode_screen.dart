
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../utils/url_policy.dart';
import '../services/session_status.dart';
import '../widgets/proxy_card.dart';
import 'webview_screen.dart';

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

  @override
  void initState() {
    super.initState();
    _urlFocus.addListener(() {
      setState(() => _showSuggestions = _urlFocus.hasFocus);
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
    final t = data?.text?.trim();
    if (t != null && t.isNotEmpty) {
      setState(() => _urlController.text = t);
    } else if (mounted) {
      context.read<AppState>().setStatus(
            'Belum ada yang disalin. Salin alamat situs dulu (mis. dari Chrome), lalu tekan Tempel lagi.',
          );
    }
  }

  Future<void> _runUrl([String? override]) async {
    final state = context.read<AppState>();
    final raw = (override ?? _urlController.text).trim();
    if (raw.isEmpty) {
      state.setStatus('Alamat situs masih kosong. Tekan "Tempel dari salinan" dulu.');
      return;
    }
    final profile = state.activeProfile;
    if (profile == null) {
      state.setStatus('Belum ada profil aktif. Buat satu lewat Pengaturan, lalu coba lagi.');
      return;
    }
    if (profile.proxy.isNotEmpty && !UrlPolicy.isValidProxy(profile.proxy)) {
      _snack('Proxy di profil salah tulis. Gunakan bentuk alamat:port, contoh 127.0.0.1:8080');
      return;
    }
    final safe = UrlPolicy.normalize(raw);
    if (safe == null) {
      _snack('Alamat situs tidak dikenali. Contoh yang benar: https://contoh.com');
      return;
    }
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
          location: state.activeLocation,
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
    final profile = state.activeProfile;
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
        _showSuggestions ? state.urlSuggestions(_urlController.text) : [];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      children: [
        // Mode banner
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(Icons.language, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'WRT Web',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Tempel alamat situs, lalu tekan Buka situs. Profil Anda ikut aktif di jendela WRT.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Active profile
        Text('Profil yang dipakai', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: const Icon(Icons.badge_outlined),
            title: Text(profile?.name ?? 'Tidak ada profil'),
            subtitle: Text(
              profile == null
                  ? 'Belum ada. Ketuk untuk memilih, atau buat di Pengaturan'
                  : [
                      if (profile.blockWebRtc) 'WebRTC off',
                      if (profile.effectiveUserAgent.isNotEmpty) 'UA custom',
                      if (profile.hasProxy) 'Proxy',
                      profile.language,
                    ].join(' · '),
            ),
            trailing: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Ganti'),
                Icon(Icons.chevron_right),
              ],
            ),
            onTap: () => _pickProfile(context, state),
          ),
        ),
        const SizedBox(height: 12),
        if (profile != null) ...[
          ProxyCard(
            // Dibangun ulang saat profil/proxy berganti agar kolom ikut berubah.
            key: ValueKey('${profile.id}|${profile.proxy}|${profile.proxyId}'),
            profile: profile,
          ),
          const SizedBox(height: 12),
        ],

        Text('Alamat situs yang ingin dibuka', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        TextField(
          controller: _urlController,
          focusNode: _urlFocus,
          decoration: InputDecoration(
            hintText: 'Contoh: https://contoh.com',
            prefixIcon: const Icon(Icons.link),
            suffixIcon: _urlController.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    tooltip: 'Hapus isian',
                    onPressed: () => setState(_urlController.clear),
                  ),
            border: const OutlineInputBorder(),
          ),
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.go,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _runUrl(),
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            constraints: const BoxConstraints(maxHeight: 160),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: suggestions.length,
              itemBuilder: (context, i) {
                final e = suggestions[i];
                return ListTile(
                  dense: true,
                  leading: Icon(
                    e.isFavorite ? Icons.star : Icons.history,
                    size: 18,
                    color: e.isFavorite ? Colors.amber : null,
                  ),
                  title: Text(
                    e.title?.isNotEmpty == true ? e.title! : e.url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(e.url, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () {
                    _urlController.text = e.url;
                    _runUrl(e.url);
                  },
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _paste,
            icon: const Icon(Icons.content_paste),
            label: const Text('Tempel dari salinan'),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => _runUrl(),
            icon: const Icon(Icons.open_in_browser),
            label: const Text('Buka situs'),
          ),
        ),
        const SizedBox(height: 20),

        Text('Perlindungan yang sedang menyala', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        _SystemChip(
          icon: Icons.fingerprint,
          label: 'Sidik perangkat (fingerprint) dari profil',
          on: profile != null,
        ),
        _SystemChip(
          icon: Icons.block,
          label: 'Blokir WebRTC (penyebab IP bocor)',
          on: profile?.blockWebRtc == true,
        ),
        _SystemChip(
          icon: Icons.dns_outlined,
          label: 'Proxy dari profil',
          on: profile?.hasProxy == true,
        ),
        _SystemChip(
          icon: Icons.cookie_outlined,
          label: 'Hapus cookie tiap sesi',
          on: state.clearCookiesEachSession,
        ),
        _SystemChip(
          icon: Icons.desktop_windows_outlined,
          label: 'Tampilan desktop otomatis',
          on: state.desktopModeDefault,
        ),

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

  void _pickProfile(BuildContext context, AppState state) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('Pilih profil yang dipakai')),
              ...state.profiles.map((p) {
                final selected = p.id == state.activeProfile?.id;
                return ListTile(
                  leading: Icon(
                    selected ? Icons.check_circle : Icons.circle_outlined,
                    color: selected ? Theme.of(ctx).colorScheme.primary : null,
                  ),
                  title: Text(p.name),
                  subtitle: Text(
                    [
                      if (p.blockWebRtc) 'WebRTC off',
                      if (p.hasProxy) 'Proxy',
                      p.language,
                    ].join(' · '),
                  ),
                  onTap: () {
                    state.setActiveProfile(p.id);
                    Navigator.pop(ctx);
                  },
                );
              }),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}

class _SystemChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool on;

  const _SystemChip({
    required this.icon,
    required this.label,
    required this.on,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(
            on ? Icons.check_circle : Icons.cancel_outlined,
            size: 18,
            color: on ? theme.colorScheme.primary : theme.colorScheme.outline,
          ),
          const SizedBox(width: 8),
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(label)),
          Text(
            on ? 'Menyala' : 'Mati',
            style: theme.textTheme.labelSmall?.copyWith(
              color: on ? theme.colorScheme.primary : theme.colorScheme.outline,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
