
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../utils/url_policy.dart';
import '../services/session_status.dart';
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
    }
  }

  Future<void> _runUrl([String? override]) async {
    final state = context.read<AppState>();
    final raw = (override ?? _urlController.text).trim();
    if (raw.isEmpty) {
      state.setStatus('Tempel URL target terlebih dahulu');
      return;
    }
    final profile = state.activeProfile;
    if (profile == null) {
      state.setStatus('Belum ada profil aktif — buka Pengaturan');
      return;
    }
    if (profile.proxy.isNotEmpty && !UrlPolicy.isValidProxy(profile.proxy)) {
      _snack('Format proxy di profil tidak valid (host:port)');
      return;
    }
    final safe = UrlPolicy.normalize(raw);
    if (safe == null) {
      _snack('URL tidak valid');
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
            'Izinkan "Tampil di atas aplikasi lain" agar status mengambang muncul, lalu jalankan lagi',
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
        state.setStatus('URL dari share siap dijalankan di WRT Web');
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
                      'Tempel URL → Cari / Jalankan → sistem profil aktif di WebView WRT',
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
        Card(
          child: ListTile(
            leading: const Icon(Icons.badge_outlined),
            title: Text(profile?.name ?? 'Tidak ada profil'),
            subtitle: Text(
              profile == null
                  ? 'Buat profil di Pengaturan'
                  : [
                      if (profile.blockWebRtc) 'WebRTC off',
                      if (profile.userAgent.isNotEmpty) 'UA custom',
                      if (profile.proxy.isNotEmpty) 'Proxy',
                      profile.language,
                    ].join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pickProfile(context, state),
          ),
        ),
        const SizedBox(height: 12),

        Text('URL target', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        TextField(
          controller: _urlController,
          focusNode: _urlFocus,
          decoration: const InputDecoration(
            hintText: 'Paste URL dari Chrome / browser…',
            prefixIcon: Icon(Icons.link),
            border: OutlineInputBorder(),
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
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _paste,
                icon: const Icon(Icons.content_paste),
                label: const Text('Paste'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: () => _runUrl(),
                icon: const Icon(Icons.search),
                label: const Text('Cari / Jalankan'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        Text('Sistem yang diaktifkan', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        _SystemChip(
          icon: Icons.fingerprint,
          label: 'Fingerprint profil',
          on: profile != null,
        ),
        _SystemChip(
          icon: Icons.block,
          label: 'Blokir WebRTC',
          on: profile?.blockWebRtc == true,
        ),
        _SystemChip(
          icon: Icons.dns_outlined,
          label: 'Proxy profil',
          on: profile?.proxy.isNotEmpty == true,
        ),
        _SystemChip(
          icon: Icons.cookie_outlined,
          label: 'Clear cookie tiap sesi',
          on: state.clearCookiesEachSession,
        ),
        _SystemChip(
          icon: Icons.desktop_windows_outlined,
          label: 'Mode desktop default',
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
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton(
            onPressed: () => _runUrl(),
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Jalankan URL dengan sistem aktif'),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Berlaku hanya di WebView WRT. Bukan browser Chrome dan bukan trafik APK lain.',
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
              const ListTile(title: Text('Profil aktif (WRT Web)')),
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
                      if (p.proxy.isNotEmpty) 'Proxy',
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
            on ? 'ON' : 'OFF',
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
