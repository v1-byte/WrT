
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/identity_profile.dart';
import '../providers/app_state.dart';
import '../services/app_lock.dart';
import '../services/map_tiles.dart';
import '../services/native_bridge.dart';
import '../services/net_route.dart';
import '../utils/app_version.dart';
import '../widgets/adaptive.dart';
import 'leak_score_screen.dart';
import 'readiness_screen.dart';
import 'session_history_screen.dart';
import 'update_screen.dart';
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
      body: ContentWidth(
        child: ListView(
        children: [
          _SectionHeader('Tampilan'),
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('Tema'),
            subtitle: Text('Warna layar: ${_themeLabel(state.themeMode)}'),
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
            subtitle: Text('Tampilan saat WRT dibuka. Otomatis = lengkap saat pertama, singkat sesudahnya'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'auto', label: Text('Otomatis')),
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
            title: const Text('Lokasi tiruan'),
            subtitle: const Text('Pilih tempat di peta, lalu pakai sebagai lokasi Anda'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const LocationScreen()),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.developer_mode),
            title: const Text('Izinkan WRT mengubah lokasi'),
            subtitle: const Text(
              'Buka pengaturan Android, lalu pilih WRT di "Pilih aplikasi lokasi palsu"',
            ),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => NativeBridge.openDeveloperSettings(),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.layers_outlined),
            title: const Text('Panel status otomatis'),
            subtitle: const Text(
              'Munculkan panel kecil di atas layar saat Anda membuka situs atau aplikasi lewat WRT',
            ),
            value: state.autoStatusOverlay,
            onChanged: (v) => state.setAutoStatusOverlay(v),
          ),
          ListTile(
            leading: const Icon(Icons.layers),
            title: const Text('Nyalakan panel status sekarang'),
            subtitle: const Text('Meminta izin bila belum ada, lalu menampilkan panel'),
            onTap: () async {
              final can = await NativeBridge.canDrawOverlays();
              if (!can) {
                await NativeBridge.requestOverlayPermission();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Nyalakan izin untuk WRT, lalu kembali ke sini dan ketuk lagi')),
                  );
                }
                return;
              }
              await NativeBridge.startOverlay(
                lines: '✓ Overlay manual\n✓ Siap dipakai',
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Panel status ditampilkan')),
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
            title: const Text('Hapus cookie tiap membuka situs'),
            subtitle: const Text('Cookie lama dibuang setiap sesi baru (Anda akan keluar dari akun)'),
            value: state.clearCookiesEachSession,
            onChanged: (v) => state.setClearCookiesEachSession(v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.desktop_windows_outlined),
            title: const Text('Tampilan desktop otomatis'),
            subtitle: const Text('Situs dibuka dengan tampilan versi komputer'),
            value: state.desktopModeDefault,
            onChanged: (v) => state.setDesktopModeDefault(v),
          ),

          SwitchListTile(
            secondary: const Icon(Icons.shield_outlined),
            title: const Text('Penjaga IP'),
            subtitle: const Text(
              'Memeriksa IP Anda sebelum halaman dibuka. Halaman diblokir bila '
              'proxy tidak bekerja atau IP tidak sama dengan yang dikunci di '
              'Setting profil. Membuka situs jadi lebih lama beberapa detik.',
            ),
            value: state.ipGuardEnabled,
            onChanged: (v) => state.setIpGuardEnabled(v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.fiber_manual_record_outlined),
            title: const Text('Tombol rekam halaman'),
            subtitle: const Text(
              'Menampilkan tombol rekam di WRT Web untuk menyimpan isi halaman '
              'ke berkas ZIP. Mati = tombol disembunyikan dan tidak ada yang direkam.',
            ),
            value: state.recordEnabled,
            onChanged: (v) => state.setRecordEnabled(v),
          ),
          ListTile(
            leading: const Icon(Icons.fact_check_outlined),
            title: const Text('Tes fitur rekam'),
            subtitle: const Text(
              'Mencoba fitur rekam dengan halaman uji di ponsel ini (tanpa internet).',
            ),
            onTap: () => _runRecorderSelfTest(context),
          ),

          _SectionHeader('WRT Droid'),
          SwitchListTile(
            secondary: const Icon(Icons.android),
            title: const Text('Tampilkan aplikasi bawaan Android'),
            subtitle: const Text('Ikut dimunculkan di daftar WRT Droid'),
            value: state.includeSystemApps,
            onChanged: (v) => state.setIncludeSystemApps(v),
          ),

          _SectionHeader('Keamanan'),
          SwitchListTile(
            secondary: const Icon(Icons.fingerprint),
            title: const Text('Kunci aplikasi'),
            subtitle: const Text(
              'Minta sidik jari, wajah, atau PIN perangkat untuk membuka WRT. '
              'Isi juga disembunyikan di aplikasi terbaru dan tangkapan layar '
              'diblokir. Mock GPS yang sedang berjalan tidak terpengaruh.',
            ),
            value: state.appLockEnabled,
            onChanged: (v) => _toggleLock(context, state, v),
          ),
          if (state.appLockEnabled) ...[
            const ListTile(
              leading: Icon(Icons.timer_outlined),
              title: Text('Minta buka kunci lagi setelah WRT ditinggalkan'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  for (final g in lockGraceOptions)
                    ButtonSegment(value: g, label: Text(lockGraceLabel(g))),
                ],
                selected: {state.lockGraceSec},
                onSelectionChanged: (s) => state.setLockGraceSec(s.first),
              ),
            ),
          ],

          _SectionHeader('Pencarian tempat dan peta'),
          const ListTile(
            leading: Icon(Icons.alt_route),
            title: Text('Rute koneksi'),
            subtitle: Text(
              'Pilih jalur internet untuk pencarian tempat dan gambar peta. '
              '"Lewat proxy" menyembunyikan IP asli dari server peta. Bila profil '
              'mewajibkan proxy tetapi tidak ada yang bekerja, koneksi dibatalkan '
              '(tidak dialihkan ke jalur langsung).',
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<RouteMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: RouteMode.proxy, label: Text('Lewat proxy')),
                ButtonSegment(value: RouteMode.direct, label: Text('Langsung')),
              ],
              selected: {state.smallRoute},
              onSelectionChanged: (s) => state.setSmallRoute(s.first),
            ),
          ),
          const _TileCacheTile(),

          _SectionHeader('Data'),
          ListTile(
            leading: const Icon(Icons.radar),
            title: const Text('Cek keamanan'),
            subtitle: const Text('Periksa apakah IP, DNS, WebRTC, zona waktu, bahasa, dan lokasi bocor'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const LeakScoreScreen()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.timeline),
            title: const Text('Riwayat sesi'),
            subtitle: Text('${state.sessions.length} sesi · disimpan di ponsel ini saja'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SessionHistoryScreen()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.system_update_alt),
            title: const Text('Pembaruan aplikasi'),
            subtitle: const Text('Cari versi WRT yang lebih baru, lalu pasang'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const UpdateScreen()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.checklist_rtl),
            title: const Text('Persiapan ponsel'),
            subtitle: const Text('Langkah awal: izin, pengaturan lokasi palsu, hemat baterai'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ReadinessScreen()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('Riwayat situs'),
            subtitle: Text('${state.history.length} situs pernah dibuka'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const HistoryScreen()),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.upload_file_outlined),
            title: const Text('Cadangkan profil (salin)'),
            subtitle: const Text('Menyalin semua profil sebagai teks, untuk disimpan atau dipindah'),
            onTap: () async {
              final json = state.exportProfilesJson();
              await Clipboard.setData(ClipboardData(text: json));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Profil disalin. Tempel di catatan untuk menyimpannya.')),
                );
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('Pulihkan profil (tempel)'),
            subtitle: const Text('Memasukkan profil dari teks cadangan yang sudah Anda salin'),
            onTap: () => _importProfiles(context, state),
          ),

          _SectionHeader('Privasi & tentang'),
          ListTile(
            leading: const Icon(Icons.security_outlined),
            title: const Text('Uji privasi'),
            subtitle: const Text('Buka situs pengecek untuk melihat apa yang terbaca tentang Anda'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AuditScreen()),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('Privasi dan batasan WRT'),
            subtitle: const Text('Apa yang bisa dan tidak bisa dilakukan WRT'),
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
            subtitle: const Text('Versi $kAppVersion'),
            onTap: () => showAboutDialog(
              context: context,
              applicationName: 'WRT',
              applicationVersion: kAppVersion,
              applicationLegalese:
                  'WRT Web + WRT Droid dalam satu APK.\n'
                  'Fingerprint hanya di WebView WRT.\n'
                  'Bukan VPN sistem. Mock location = test provider Android.',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.settings_applications),
            title: const Text('Pengaturan WRT di Android'),
            subtitle: const Text('Izin, notifikasi, dan penyimpanan WRT'),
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
      ),
    );
  }

  /// Konfirmasi dengan autentikasi sebelum mengubah kunci (mencegah orang lain
  /// yang memegang ponsel yang sedang terbuka mematikannya).
  Future<void> _toggleLock(BuildContext context, AppState state, bool on) async {
    final auth = LocalAuthenticator();
    final messenger = ScaffoldMessenger.of(context);
    if (on && !await auth.isAvailable()) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Atur dulu kunci layar atau biometrik di pengaturan Android.'),
      ));
      return;
    }
    final r = await auth.authenticate(
      on ? 'Konfirmasi untuk mengaktifkan kunci WRT' : 'Konfirmasi untuk mematikan kunci WRT',
    );
    if (r == AuthOutcome.success) {
      await state.setAppLockEnabled(on);
    } else {
      messenger.showSnackBar(const SnackBar(content: Text('Autentikasi dibatalkan atau gagal.')));
    }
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
          const SnackBar(content: Text('Belum ada yang disalin. Salin teks cadangan profil dulu, lalu coba lagi.')),
        );
      }
      return;
    }
    try {
      final n = await state.importProfilesJson(raw);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$n profil berhasil dipulihkan')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Teks yang disalin bukan cadangan profil yang benar ($e)')),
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
              const ListTile(title: Text('Pilih profil yang dipakai')),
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
      appBar: AppBar(title: const Text('Profil identitas')),
      floatingActionButton: FloatingActionButton.extended(
        tooltip: 'Buat profil baru',
        icon: const Icon(Icons.add),
        label: const Text('Tambah profil'),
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
      body: ListView.builder(
        padding: const EdgeInsets.only(bottom: 88),
        itemCount: state.profiles.length,
        itemBuilder: (context, i) {
          final p = state.profiles[i];
          final active = p.id == state.activeProfile?.id;
          return ListTile(
            leading: Icon(
              active ? Icons.person : Icons.person_outline,
              color: active ? Theme.of(context).colorScheme.primary : null,
            ),
            title: Text(active ? '${p.name} (dipakai)' : p.name),
            subtitle: Text(
              '${p.language} · ${p.timezone}'
              '${p.blockWebRtc ? ' · WebRTC off' : ''}'
              '${p.proxy.isNotEmpty ? ' · proxy' : ''}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Ubah profil ini',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ProfileEditScreen(profile: p),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Hapus profil ini',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _confirmDelete(context, state, p),
                ),
              ],
            ),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ProfileEditScreen(profile: p),
                ),
              );
            },
            onLongPress: () => _confirmDelete(context, state, p),
          );
        },
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    AppState state,
    IdentityProfile p,
  ) async {
    if (state.profiles.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profil terakhir tidak bisa dihapus. Minimal harus ada satu.')),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus profil ini?'),
        content: Text('Profil "${p.name}" akan dihapus dan tidak bisa dikembalikan.'),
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
          title: const Text('Tombol "Tanya AI"'),
          subtitle: const Text('Asisten AI (Kopilot) yang menjawab pertanyaan dan membantu mendiagnosa jaringan'),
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
                    labelText: 'Kunci API OpenRouter',
                    hintText: 'sk-or-v1-…',
                    suffixIcon: IconButton(
                      icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                      tooltip: _hide ? 'Tampilkan kunci' : 'Sembunyikan kunci',
                      onPressed: () => setState(() => _hide = !_hide),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _model,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Model AI',
                    helperText: 'Biarkan seperti ini bila tidak yakin',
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
          Expanded(child: Text('Sedang mencoba fitur rekam…')),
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
      title: Text(allOk ? 'Fitur rekam berfungsi' : 'Fitur rekam bermasalah'),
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

/// Ukuran cache tile + saklar + hapus.
class _TileCacheTile extends StatefulWidget {
  const _TileCacheTile();

  @override
  State<_TileCacheTile> createState() => _TileCacheTileState();
}

class _TileCacheTileState extends State<_TileCacheTile> {
  int? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    int b;
    try {
      b = await (await openTileCache()).sizeBytes();
    } catch (_) {
      b = 0;
    }
    if (mounted) setState(() => _bytes = b);
  }

  String get _size {
    final b = _bytes;
    if (b == null) return 'menghitung…';
    if (b < 1024 * 1024) return '${(b / 1024).round()} KB';
    return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.map_outlined),
          title: const Text('Simpan peta untuk dipakai offline'),
          subtitle: Text(
            'Bagian peta yang pernah dilihat disimpan di ponsel (maksimal 80 MB) '
            'agar tetap tampil tanpa internet. Terpakai: $_size. Berlaku mulai '
            'layar Lokasi berikutnya.',
          ),
          value: state.tileCacheEnabled,
          onChanged: state.setTileCacheEnabled,
        ),
        ListTile(
          leading: const Icon(Icons.delete_outline),
          title: const Text('Hapus peta yang tersimpan'),
          subtitle: const Text('Mengosongkan ruang penyimpanan yang dipakai peta'),
          onTap: () async {
            final messenger = ScaffoldMessenger.of(context);
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Hapus peta tersimpan?'),
                content: const Text('Peta akan diunduh lagi saat dibutuhkan.'),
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
            if (ok != true) return;
            await (await openTileCache()).clear();
            await _load();
            messenger.showSnackBar(const SnackBar(content: Text('Peta tersimpan sudah dihapus')));
          },
        ),
      ],
    );
  }
}
