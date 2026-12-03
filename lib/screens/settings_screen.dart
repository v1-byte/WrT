
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../services/native_bridge.dart';
import '../services/recorder_selftest.dart';
import 'audit_screen.dart';
import 'history_screen.dart';
import 'location_screen.dart';
import 'privacy_screen.dart';
import 'profile_edit_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: ListView(
        children: [
          _SectionHeader('Tampilan'),
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('Tema'),
            subtitle: Text(_themeLabel(state.themeMode)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'system', label: Text('Sistem'), icon: Icon(Icons.brightness_auto, size: 18)),
                ButtonSegment(value: 'light', label: Text('Terang'), icon: Icon(Icons.light_mode, size: 18)),
                ButtonSegment(value: 'dark', label: Text('Gelap'), icon: Icon(Icons.dark_mode, size: 18)),
              ],
              selected: {state.themeMode},
              onSelectionChanged: (s) => state.setThemeMode(s.first),
            ),
          ),
          const ListTile(
            leading: Icon(Icons.movie_filter_outlined),
            title: Text('Animasi pembuka'),
            subtitle: Text('Auto: penuh saat pertama, singkat sesudahnya'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'auto', label: Text('Auto')),
                ButtonSegment(value: 'full', label: Text('Penuh')),
                ButtonSegment(value: 'short', label: Text('Singkat')),
                ButtonSegment(value: 'off', label: Text('Mati')),
              ],
              selected: {state.splashMode},
              onSelectionChanged: (s) => state.setSplashMode(s.first),
            ),
          ),
          const SizedBox(height: 8),
          _SectionHeader('Kopilot AI'),
          const _CopilotSettings(),
          const SizedBox(height: 8),
          _SectionHeader('Lokasi & overlay'),
          ListTile(
            leading: const Icon(Icons.my_location),
            title: const Text('Atur lokasi tiruan'),
            subtitle: const Text('Cursor map · aktifkan mock GPS'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const LocationScreen()),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.developer_mode),
            title: const Text('Opsi pengembang (lokasi tiruan)'),
            subtitle: const Text('Pilih WRT sebagai aplikasi mock location'),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => NativeBridge.openDeveloperSettings(),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.layers_outlined),
            title: const Text('Status mengambang otomatis'),
            subtitle: const Text('Tampilkan panel ✓ sistem saat Jalankan Web/Droid'),
            value: state.autoStatusOverlay,
            onChanged: (v) => state.setAutoStatusOverlay(v),
          ),
          ListTile(
            leading: const Icon(Icons.layers),
            title: const Text('Kelola overlay sekarang'),
            subtitle: const Text('Minta izin / nyalakan panel status'),
            onTap: () async {
              final can = await NativeBridge.canDrawOverlays();
              if (!can) {
                await NativeBridge.requestOverlayPermission();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Aktifkan izin, lalu kembali ke sini')),
                  );
                }
                return;
              }
              await NativeBridge.startOverlay(
                lines: '✓ Overlay manual\n✓ Siap dipakai',
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Overlay ditampilkan')),
                );
              }
            },
          ),

          _SectionHeader('WRT Web'),
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: const Text('Profil aktif'),
            subtitle: Text(state.activeProfile?.name ?? '—'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showProfilePicker(context, state),
          ),
          ListTile(
            leading: const Icon(Icons.manage_accounts_outlined),
            title: const Text('Kelola profil identitas'),
            subtitle: Text('${state.profiles.length} profil'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ProfileListScreen()),
              );
            },
          ),
          SwitchListTile(
            secondary: const Icon(Icons.cookie_outlined),
            title: const Text('Bersihkan cookie tiap sesi Web'),
            value: state.clearCookiesEachSession,
            onChanged: (v) => state.setClearCookiesEachSession(v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.desktop_windows_outlined),
            title: const Text('Mode desktop default'),
            value: state.desktopModeDefault,
            onChanged: (v) => state.setDesktopModeDefault(v),
          ),

          SwitchListTile(
            secondary: const Icon(Icons.fiber_manual_record_outlined),
            title: const Text('Fitur rekam halaman'),
            subtitle: const Text(
              'Menampilkan tombol rekam di WRT Web (simpan HTML/CSS/JSON ke ZIP). '
              'Mati = tombol disembunyikan dan tidak ada yang direkam.',
            ),
            value: state.recordEnabled,
            onChanged: (v) => state.setRecordEnabled(v),
          ),
          ListTile(
            leading: const Icon(Icons.fact_check_outlined),
            title: const Text('Uji perekam di perangkat ini'),
            subtitle: const Text(
              'Menguji kait fetch/XHR, snapshot, dan ZIP dengan halaman uji lokal '
              '(tanpa internet).',
            ),
            onTap: () => _runRecorderSelfTest(context),
          ),

          _SectionHeader('WRT Droid'),
          SwitchListTile(
            secondary: const Icon(Icons.android),
            title: const Text('Tampilkan aplikasi sistem'),
            value: state.includeSystemApps,
            onChanged: (v) => state.setIncludeSystemApps(v),
          ),

          _SectionHeader('Data'),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('Riwayat URL'),
            subtitle: Text('${state.history.length} entri'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const HistoryScreen()),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.upload_file_outlined),
            title: const Text('Ekspor profil (JSON)'),
            onTap: () async {
              final json = state.exportProfilesJson();
              await Clipboard.setData(ClipboardData(text: json));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('JSON disalin ke clipboard')),
                );
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('Impor profil (JSON)'),
            onTap: () => _importProfiles(context, state),
          ),

          _SectionHeader('Privasi & tentang'),
          ListTile(
            leading: const Icon(Icons.security_outlined),
            title: const Text('Audit privasi'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AuditScreen()),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('Privasi & batasan'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const PrivacyScreen()),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('Tentang WRT'),
            subtitle: const Text('Versi 1.5.0'),
            onTap: () => showAboutDialog(
              context: context,
              applicationName: 'WRT',
              applicationVersion: '1.5.0',
              applicationLegalese:
                  'WRT Web + WRT Droid dalam satu APK.\n'
                  'Fingerprint hanya di WebView WRT.\n'
                  'Bukan VPN sistem. Mock location = test provider Android.',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.settings_applications),
            title: const Text('Info aplikasi di Android'),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => NativeBridge.openAppSettings(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            child: Text(
              'WRT untuk pengujian privasi di perangkat Anda. '
              'Tidak menjamin anonimitas penuh. Patuhi hukum setempat.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _themeLabel(String m) {
    switch (m) {
      case 'light':
        return 'Selalu terang';
      case 'dark':
        return 'Selalu gelap';
      default:
        return 'Ikuti sistem';
    }
  }

  Future<void> _importProfiles(BuildContext context, AppState state) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim();
    if (raw == null || raw.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Clipboard kosong')),
        );
      }
      return;
    }
    try {
      final n = await state.importProfilesJson(raw);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$n profil diimpor/diperbarui')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal impor: $e')),
        );
      }
    }
  }

  void _showProfilePicker(BuildContext context, AppState state) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('Pilih profil aktif')),
              ...state.profiles.map((p) {
                final selected = p.id == state.activeProfile?.id;
                return ListTile(
                  leading: Icon(
                    selected ? Icons.check_circle : Icons.circle_outlined,
                    color: selected ? Theme.of(ctx).colorScheme.primary : null,
                  ),
                  title: Text(p.name),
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

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
      child: Text(
        title.toUpperCase(),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
      ),
    );
  }
}

class ProfileListScreen extends StatelessWidget {
  const ProfileListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profil identitas'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () async {
              final p = await state.createProfile();
              if (context.mounted) {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ProfileEditScreen(profile: p),
                  ),
                );
              }
            },
          ),
        ],
      ),
      body: ListView.builder(
        itemCount: state.profiles.length,
        itemBuilder: (context, i) {
          final p = state.profiles[i];
          final active = p.id == state.activeProfile?.id;
          return ListTile(
            leading: Icon(
              active ? Icons.person : Icons.person_outline,
              color: active ? Theme.of(context).colorScheme.primary : null,
            ),
            title: Text(p.name),
            subtitle: Text(
              '${p.language} · ${p.timezone}'
              '${p.blockWebRtc ? ' · WebRTC off' : ''}'
              '${p.proxy.isNotEmpty ? ' · proxy' : ''}',
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ProfileEditScreen(profile: p),
                ),
              );
            },
            onLongPress: () async {
              if (state.profiles.length <= 1) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Minimal satu profil harus ada')),
                );
                return;
              }
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Hapus profil?'),
                  content: Text('Hapus "${p.name}"?'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Batal'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Hapus'),
                    ),
                  ],
                ),
              );
              if (ok == true) await state.deleteProfile(p.id);
            },
          );
        },
      ),
    );
  }
}

/// Pengaturan Kopilot AI: saklar on/off + API key & model OpenRouter.
class _CopilotSettings extends StatefulWidget {
  const _CopilotSettings();

  @override
  State<_CopilotSettings> createState() => _CopilotSettingsState();
}

class _CopilotSettingsState extends State<_CopilotSettings> {
  late final TextEditingController _key;
  late final TextEditingController _model;
  bool _hide = true;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    _key = TextEditingController(text: s.openRouterKey);
    _model = TextEditingController(text: s.openRouterModel);
  }

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await context
        .read<AppState>()
        .setOpenRouterConfig(key: _key.text, model: _model.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Pengaturan Kopilot disimpan')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.auto_awesome),
          title: const Text('Tombol Kopilot AI'),
          subtitle: const Text('Tampilkan tombol kopilot (OpenRouter) di layar utama'),
          value: state.copilotEnabled,
          onChanged: state.setCopilotEnabled,
        ),
        if (state.copilotEnabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _key,
                  obscureText: _hide,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'API key OpenRouter',
                    hintText: 'sk-or-v1-…',
                    suffixIcon: IconButton(
                      icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setState(() => _hide = !_hide),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _model,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Model',
                    hintText: 'openrouter/auto',
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Pesan Anda dikirim ke OpenRouter dan penyedia model yang dipilih. '
                  'API key disimpan lokal di perangkat. Jangan kirim data rahasia.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Simpan'),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

Future<void> _runRecorderSelfTest(BuildContext context) async {
  final nav = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 16),
          Expanded(child: Text('Menguji perekam…')),
        ],
      ),
    ),
  );
  List<SelfTestStep> steps;
  try {
    steps = await runRecorderSelfTest();
  } catch (e) {
    steps = [SelfTestStep('Uji perekam', false, '$e')];
  }
  if (!context.mounted) return;
  nav.pop();
  final allOk = steps.every((s) => s.ok);
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(allOk ? 'Uji perekam: lulus' : 'Uji perekam: ada yang gagal'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final s in steps)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text('${s.ok ? '✓' : '✗'} ${s.name}\n${s.detail}'),
              ),
            const Text(
              'Belum diuji di sini: lembar bagikan, unduh aset lewat proxy, dan '
              'halaman nyata. Coba itu langsung di WRT Web.',
              style: TextStyle(fontStyle: FontStyle.italic),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tutup')),
      ],
    ),
  );
}
