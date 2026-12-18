
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/identity_profile.dart';
import 'home_screen.dart';
import 'har_files_screen.dart';
import '../providers/app_state.dart';
import '../services/app_lock.dart';
import '../services/map_tiles.dart';
import '../services/native_bridge.dart';
import '../services/net_route.dart';
import '../services/built_in_ai_config.dart';
import '../services/ai_provider.dart';
import '../utils/app_version.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive.dart';
import 'consent_screen.dart';
import 'leak_score_screen.dart';
import 'readiness_screen.dart';
import 'recordings_screen.dart';
import 'session_history_screen.dart';
import 'update_screen.dart';
import '../services/recorder_selftest.dart';
import 'audit_screen.dart';
import 'history_screen.dart';
import 'location_screen.dart';
import 'router_settings_screen.dart';
import 'privacy_screen.dart';
import 'profile_edit_screen.dart';
import 'device_profile_screen.dart';
import 'features_screen.dart';
import '../widgets/help_sheet.dart';
import '../widgets/spring_switch.dart';
import '../widgets/brand_images.dart';
import '../services/app_log.dart';
import 'log_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

/// Satu bagian Pengaturan: judul, kata kunci untuk pencarian, dan isinya.
class _SettingsSection {
  final String title;
  final String keywords;
  final List<Widget> children;
  const _SettingsSection(this.title, this.keywords, this.children);

  String get haystack => '${title.toLowerCase()} $keywords';
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);

        final sections = <_SettingsSection>[
          _SettingsSection(
            'Profil perangkat',
            'berlaku dan disimpan dns droid lalu lokasi nama profil proxy satu sekali setting software tempat untuk web wrt',
            [
              Card(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: ListTile(
              leading: const Icon(Icons.badge_outlined),
              title: const Text('Setting profil'),
              subtitle: Text(_profileSummary(state)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DeviceProfileScreen()),
              ),
            ),
          ),
              const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              'Satu tempat untuk nama HP, IP, lokasi, software, proxy, dan DNS. '
              'Disimpan sekali, lalu berlaku di WRT Web dan WRT Droid.',
            ),
          ),
            ],
          ),
          _SettingsSection(
            'Tampilan',
            'animasi auto dari dark dibuka full gelap layar lengkap light mati off otomatis palet pembuka penuh pertama pilih saat salah satu sesudahnya short singkat sistem system tampilan tema terang tujuh utama warna wrt',
            [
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
            leading: Icon(Icons.color_lens_outlined),
            title: Text('Palet warna'),
            subtitle: Text('Pilih salah satu dari tujuh warna utama.'),
          ),
              const _ThemePalettePicker(),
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
            ],
          ),
          _SettingsSection(
            'Kopilot AI',
            'agen ai api baca izin kopilot kunci layar model provider groq gemini gpt worker',
            [
              const _CopilotSettings(),
              const SizedBox(height: 8),
            ],
          ),
          _SettingsSection(
            'Lokasi & overlay',
            'router wifi kecepatan huawei 192.168.8.1 tema gelap terang kapsul partikel animasi efek hemat baterai ada anda android aplikasi atas atau badge belum bila buka dan dipakai ditampilkan engine izin izinkan jaringan kekuatan kembali ketuk lagi lalu layar lewat lokasi manual membuka meminta menampilkan mengubah munculkan nama nyalakan otomatis overlay pakai palsu pengaturan perangkat peta pilih saat sebagai sekarang siap sini situs tempat tiruan untuk wrt',
            [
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
              ListTile(
            leading: const Icon(Icons.router_outlined),
            title: const Text('Router (Kecepatan WiFi)'),
            subtitle: const Text('Alamat dan kata sandi router untuk bagian Kecepatan WiFi di W Engine'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const RouterSettingsScreen()),
              );
            },
          ),
              SpringSwitchListTile(
            secondary: const Icon(Icons.layers_outlined),
            title: const Text('W Engine otomatis'),
            subtitle: const Text(
              'Munculkan badge W Engine (nama perangkat dan kekuatan jaringan) di atas layar saat Anda membuka situs atau aplikasi lewat WRT',
            ),
            value: state.autoStatusOverlay,
            onChanged: (v) => state.setAutoStatusOverlay(v),
          ),
              const _OverlayThemeTile(),
              const _OverlayParticleTile(),
              ListTile(
            leading: const Icon(Icons.layers),
            title: const Text('Nyalakan W Engine sekarang'),
            subtitle: const Text('Meminta izin bila belum ada, lalu menampilkan badge W Engine di luar WRT'),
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
                  const SnackBar(content: Text('W Engine aktif, tampil saat Anda keluar dari WRT')),
                );
              }
            },
          ),
            ],
          ),
          _SettingsSection(
            'WRT Web',
            'ada akan aktif akun anda atau bagikan baru beberapa bekerja berkas bila bisa cookie dan dari dengan desktop detik diblokir dibuang dibuka dikunci dimulai direkam disembunyikan disimpan fitur halaman hapus har hasil ini internet isi jadi jaringan keluar komputer lama lebih lihat mati membuka memeriksa menampilkan mencoba menyimpan merekam otomatis penjaga permintaan ponsel profil proxy rekam rekaman sama saring sebelum sesi setiap setting situs sudah tampilan tanpa terlihat tes tetap tiap tidak tombol uji untuk versi web wrt yang zip',
            [
              ListTile(
            leading: const Icon(Icons.person_outline),
            title: const Text('Profil aktif'),
            subtitle: Text(state.activeProfile?.name ?? '—'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showProfilePicker(context, state),
          ),
              ListTile(
            leading: const Icon(Icons.network_check),
            title: const Text('Berkas HAR'),
            subtitle: const Text('Rekaman jaringan: lihat, saring, bagikan, hapus'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HarFilesScreen())),
          ),
              ListTile(
            leading: const Icon(Icons.folder_zip_outlined),
            title: const Text('Rekam halaman (ZIP)'),
            subtitle: const Text('Hasil tombol rekam halaman: lihat, bagikan, hapus'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RecordingsScreen())),
          ),
              SpringSwitchListTile(
            secondary: const Icon(Icons.cookie_outlined),
            title: const Text('Hapus cookie tiap membuka situs'),
            subtitle: const Text('Cookie lama dibuang setiap sesi baru (Anda akan keluar dari akun)'),
            value: state.clearCookiesEachSession,
            onChanged: (v) => state.setClearCookiesEachSession(v),
          ),
              SpringSwitchListTile(
            secondary: const Icon(Icons.desktop_windows_outlined),
            title: const Text('Tampilan desktop otomatis'),
            subtitle: const Text('Situs dibuka dengan tampilan versi komputer'),
            value: state.desktopModeDefault,
            onChanged: (v) => state.setDesktopModeDefault(v),
          ),
              SpringSwitchListTile(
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
              SpringSwitchListTile(
            secondary: const Icon(Icons.network_check),
            title: const Text('Fitur HAR (rekam jaringan)'),
            subtitle: const Text(
              'Menampilkan tombol HAR di WRT Web untuk merekam permintaan jaringan '
              'yang terlihat dari halaman, disimpan ke Berkas HAR. Mati = tombol '
              'disembunyikan dan rekaman baru tidak bisa dimulai. Berkas yang sudah '
              'ada tetap bisa dibuka.',
            ),
            value: state.harEnabled,
            onChanged: (v) => state.setHarEnabled(v),
          ),
              SpringSwitchListTile(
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
            ],
          ),
          _SettingsSection(
            'WRT Droid',
            'android aplikasi bawaan daftar dimunculkan droid ikut tampilkan wrt',
            [
              SpringSwitchListTile(
            secondary: const Icon(Icons.android),
            title: const Text('Tampilkan aplikasi bawaan Android'),
            subtitle: const Text('Ikut dimunculkan di daftar WRT Droid'),
            value: state.includeSystemApps,
            onChanged: (v) => state.setIncludeSystemApps(v),
          ),
            ],
          ),
          _SettingsSection(
            'Keamanan',
            'aplikasi atau berjalan buka dan diblokir disembunyikan ditinggalkan gps isi jari juga kunci lagi layar membuka minta mock perangkat pin sedang setelah sidik tangkapan terbaru terpengaruh tidak untuk wajah wrt yang',
            [
              SpringSwitchListTile(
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
            ],
          ),
          _SettingsSection(
            'Pencarian tempat dan peta',
            'ada asli bekerja bila cache cadangan dan dari dialihkan dibatalkan gambar internet jalur koneksi langsung lewat menyembunyikan mewajibkan pencarian peta pilih profil proxy rute server tempat tetapi tidak tile untuk yang',
            [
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
            ],
          ),
          _SettingsSection(
            'Data',
            'aktivitas anda apakah aplikasi awal bahasa baru baterai bocor cadangan cadangkan cara cari catatan cek daftar dan dengan dibuka disalin disimpan dns galat hemat ikut ini izin kata keamanan kejadian lalu langkah lebih log lokasi memasukkan memperbaikinya menyalin menyimpannya palsu pasang pembaruan pengaturan periksa pernah persiapan ponsel profil proxy pulihkan riwayat saja salin sandi semua sesi situs skenario sudah tempel tidak untuk versi waktu webrtc wrt yang zona',
            [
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
            title: const Text('Cadangkan profil dan skenario (salin)'),
            subtitle: const Text(
                'Menyalin profil, skenario, dan daftar proxy. Kata sandi proxy tidak ikut.'),
            onTap: () async {
              final json = state.exportProfilesJson();
              await Clipboard.setData(ClipboardData(text: json));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Cadangan disalin. Tempel di catatan untuk menyimpannya.')),
                );
              }
            },
          ),
              ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('Pulihkan profil dan skenario (tempel)'),
            subtitle: const Text('Memasukkan cadangan yang sudah Anda salin'),
            onTap: () => _importProfiles(context, state),
          ),
              ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('Log aktivitas'),
            subtitle: const Text('Semua kejadian dan galat, dengan cara memperbaikinya'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const LogScreen()),
            ),
          ),
            ],
          ),
          _SettingsSection(
            'Panduan',
            'bantuan cara fitur memakai semua',
            [
              ListTile(
            leading: const Icon(Icons.help_outline),
            title: const Text('Bantuan: cara memakai'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showHelpSheet(
              context,
              webMode: true,
              onOpenFeatures: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const FeaturesScreen()),
              ),
            ),
          ),
              ListTile(
            leading: const Icon(Icons.apps),
            title: const Text('Semua fitur'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const FeaturesScreen()),
            ),
          ),
            ],
          ),
          _SettingsSection(
            'Privasi & tentang',
            'anda android anonimitas apa apk baca batasan bisa buka bukan dalam dan dilakukan droid fingerprint hanya hukum izin location melihat menjamin mock notifikasi patuhi pengaturan pengecek pengujian penuh penyimpanan perangkat peringatan persetujuan privasi provider satu setempat sistem situs tentang terbaca test tidak uji ulang untuk versi vpn web webview wrt yang',
            [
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
            leading: const Icon(Icons.fact_check_outlined),
            title: const Text('Persetujuan & izin'),
            subtitle: const Text('Baca ulang peringatan, izin, dan batasan'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const ConsentScreen(readOnly: true),
                ),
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
        ];
        final words = _query.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
        final visible = sections.where((sec) => words.every((w) => sec.haystack.contains(w))).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pengaturan'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Kembali',
          onPressed: () {
            if (Navigator.canPop(context)) {
              Navigator.pop(context);
            } else {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (_) => const HomeScreen()),
              );
            }
          },
        ),
      ),
      body: ContentWidth(
        child: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Cari pengaturan',
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: 'Hapus pencarian',
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
            ),
          ),
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Tidak ada pengaturan yang cocok dengan "$_query".',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final sec in visible) ...[
              _SectionHeader(
                sec.title,
                leading: sec.title == 'Kopilot AI' ? const CopilotMascot(size: 24) : null,
              ),
              for (var i = 0; i < sec.children.length; i++)
                KeyedSubtree(
                  key: ValueKey('${sec.title}#$i'),
                  child: sec.children[i],
                ),
            ],],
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

  static String _profileSummary(AppState s) {
    final d = s.deviceProfile;
    if (!d.isComplete) {
      return 'Belum lengkap. Ketuk untuk mengisi nama HP, IP, lokasi, email, proxy, dan DNS';
    }
    return '${d.name} · IP ${d.ip} · ${d.location}';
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
      // Pratinjau dulu: tidak ada data yang berubah sebelum pengguna setuju.
      final preview = await state.previewBackupJson(raw);
      if (preview.isEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Cadangan ini tidak berisi profil, skenario, atau proxy yang bisa dipulihkan.')),
          );
        }
        return;
      }
      if (!context.mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: const Text('Pulihkan cadangan ini?'),
          content: Text(preview.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(preview.proxiesCredentialsReset > 0
                  ? 'Pulihkan dan hapus kata sandi'
                  : 'Pulihkan'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      final r = await state.importProfilesJson(raw);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(r.summary), duration: const Duration(seconds: 6)),
        );
      }
    } catch (e) {
      AppLog.add(AppLogLevel.error, 'profil', 'Pemulihan cadangan gagal: $e');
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
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(child: Column(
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
          )),
        );
      },
    );
  }
}

class _ThemePalettePicker extends StatefulWidget {
  const _ThemePalettePicker();

  @override
  State<_ThemePalettePicker> createState() => _ThemePalettePickerState();
}

class _ThemePalettePickerState extends State<_ThemePalettePicker> {
  late String _draftPaletteId;

  @override
  void initState() {
    super.initState();
    _draftPaletteId = context.read<AppState>().themePalette;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final brightness = switch (state.themeMode) {
      'light' => Brightness.light,
      'dark' => Brightness.dark,
      _ => Theme.of(context).brightness,
    };
    final palette = themePaletteById(_draftPaletteId);
    final active = _draftPaletteId == state.themePalette;
    final previewTheme = buildAppTheme(
      palette.primary(brightness),
      brightness,
      accent: palette.accent(brightness),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: ThemePalette.all.map((option) {
              return ChoiceChip(
                avatar: CircleAvatar(
                  backgroundColor: option.primary(brightness),
                  child: CircleAvatar(
                    radius: 5,
                    backgroundColor: option.accent(brightness),
                  ),
                ),
                label: Text(option.label),
                selected: _draftPaletteId == option.id,
                onSelected: (selected) {
                  if (selected) setState(() => _draftPaletteId = option.id);
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          Theme(
            data: previewTheme,
            child: Builder(
              builder: (previewContext) {
                final colors = Theme.of(previewContext).colorScheme;
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pratinjau tema',
                          style: Theme.of(previewContext).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Contoh tampilan dengan palet ${palette.label}.',
                          style: Theme.of(previewContext).textTheme.bodyMedium
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: colors.outlineVariant),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.palette_outlined, color: colors.primary),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Permukaan dan teks contoh',
                                  style: TextStyle(color: colors.onSurface),
                                ),
                              ),
                              Icon(Icons.circle, color: colors.secondary, size: 18),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: () {},
                          icon: const Icon(Icons.check),
                          label: const Text('Tombol contoh'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: active ? null : () => state.setThemePalette(_draftPaletteId),
            icon: Icon(active ? Icons.check_circle_outline : Icons.palette_outlined),
            label: Text(active ? 'Tema aktif' : 'Terapkan tema'),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final Widget? leading;
  const _SectionHeader(this.title, {this.leading});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 8)],
          Text(
            title.toUpperCase(),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
          ),
        ],
      ),
    );
  }
}

class ProfileListScreen extends StatefulWidget {
  const ProfileListScreen({super.key});

  @override
  State<ProfileListScreen> createState() => _ProfileListScreenState();
}

class _ProfileListScreenState extends State<ProfileListScreen> {
  bool _busy = false; // cegah ketukan ganda "Tambah profil" membuat dua profil

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return Scaffold(
      appBar: AppBar(title: const Text('Profil identitas')),
      floatingActionButton: FloatingActionButton.extended(
        tooltip: 'Buat profil baru',
        icon: const Icon(Icons.add),
        label: const Text('Tambah profil'),
        onPressed: _busy
            ? null
            : () async {
                setState(() => _busy = true);
                try {
                  final p = await state.createProfile();
                  if (!mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ProfileEditScreen(profile: p),
                    ),
                  );
                } finally {
                  if (mounted) setState(() => _busy = false);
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
              '${p.hasProxy ? ' · proxy' : ''}',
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
        scrollable: true,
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

/// Pengaturan Kopilot AI: saklar on/off + provider, API key, endpoint, dan model.
class _CopilotSettings extends StatefulWidget {
  const _CopilotSettings();

  @override
  State<_CopilotSettings> createState() => _CopilotSettingsState();
}

class _CopilotSettingsState extends State<_CopilotSettings> {
  late final TextEditingController _key;
  late final TextEditingController _model;
  late final TextEditingController _workerEndpoint;
  late AiProvider _provider;
  bool _hide = true;
  final Set<String> _unlockedModels = {};

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    _provider = s.aiProvider;
    _key = TextEditingController(text: s.aiKey);
    _model = TextEditingController(text: s.aiModel);
    _workerEndpoint = TextEditingController(text: s.aiWorkerEndpoint);
  }

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    _workerEndpoint.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_provider == AiProvider.cloudflareWorker) {
      try {
        normalizeWorkerEndpoint(_workerEndpoint.text);
      } on FormatException catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.message)),
          );
        }
        return;
      }
    }
    await context
        .read<AppState>()
        .setAiConfig(
          provider: _provider.id,
          key: _key.text,
          model: _model.text,
          workerEndpoint: _workerEndpoint.text,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Pengaturan Kopilot disimpan')),
    );
  }

  Future<void> _chooseModel(AiModelOption preset) async {
    if (!_unlockedModels.contains(preset.id)) {
      final lock = TextEditingController();
      final entered = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Buka model ${preset.label}'),
          content: TextField(
            controller: lock,
            autofocus: true,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Kunci lock model',
              hintText: 'Masukkan kunci',
            ),
            onSubmitted: (value) => Navigator.pop(ctx, value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, lock.text),
              child: const Text('Buka'),
            ),
          ],
        ),
      );
      lock.dispose();
      if (entered != modelAccessLockKey) {
        if (entered != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Kunci model salah.')),
          );
        }
        return;
      }
      _unlockedModels.add(preset.id);
    }
    setState(() => _model.text = preset.id);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    return Column(
      children: [
        SpringSwitchListTile(
          title: const Text('Tombol "Tanya AI"'),
          subtitle: const Text('Asisten AI (Kopilot) yang menjawab pertanyaan dan membantu mendiagnosa jaringan'),
          value: state.copilotEnabled,
          onChanged: state.setCopilotEnabled,
        ),
        if (state.copilotEnabled) const _AiFloatSettings(),
        if (state.copilotEnabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<AiProvider>(
                  value: _provider,
                  decoration: const InputDecoration(labelText: 'Provider AI'),
                  items: [
                    for (final provider in AiProvider.values)
                      DropdownMenuItem(
                        value: provider,
                        child: Text(provider.label),
                      ),
                  ],
                  onChanged: (provider) {
                    if (provider == null) return;
                    setState(() {
                      _provider = provider;
                      _key.text = state.aiKeyFor(provider);
                      _model.text = provider.defaultModel;
                    });
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _key,
                  obscureText: _hide,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'API key ${_provider.label}',
                    hintText: 'Tempel API key provider terpilih',
                    suffixIcon: IconButton(
                      icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                      tooltip: _hide ? 'Tampilkan kunci' : 'Sembunyikan kunci',
                      onPressed: () => setState(() => _hide = !_hide),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (_provider == AiProvider.cloudflareWorker) ...[
                  TextField(
                    controller: _workerEndpoint,
                    autocorrect: false,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'URL Cloudflare Worker / Workers AI',
                      hintText: 'https://…/v1  atau …/v1/chat/completions',
                      helperText: 'Untuk Workers AI langsung, URL perlu menyertakan account ID. WRT menambahkan /v1/chat/completions bila perlu.',
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final p in _provider.models)
                      ActionChip(
                        avatar: Icon(
                          _unlockedModels.contains(p.id)
                              ? Icons.lock_open
                              : Icons.lock_outline,
                          size: 16,
                        ),
                        label: Text(p.label),
                        tooltip: p.id,
                        onPressed: () => _chooseModel(p),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _model,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'Model ${_provider.label}',
                    helperText: 'ID model harus tersedia di akun/provider Anda.',
                    hintText: _provider.defaultModel,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'API key disimpan terenkripsi di perangkat dan dikirim langsung ke provider terpilih. '
                  'Worker harus Anda deploy/kelola sendiri; jangan masukkan secret ke URL. '
                  'Untuk produksi bersama, gunakan Worker terproteksi dan batasi akses.',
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

/// Pengaturan AI di atas web/aplikasi lain: izin baca layar (Aksesibilitas),
/// saklar "baca layar", dan tombol AI melayang.
class _AiFloatSettings extends StatefulWidget {
  const _AiFloatSettings();

  @override
  State<_AiFloatSettings> createState() => _AiFloatSettingsState();
}

class _AiFloatSettingsState extends State<_AiFloatSettings>
    with WidgetsBindingObserver {
  bool _a11y = false;
  bool _floatOn = false;
  bool _aicc = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final st = await NativeBridge.aiState();
    if (!mounted) return;
    setState(() {
      _a11y = st['accessibility'] == true;
      _floatOn = st['overlay'] == true;
      _aicc = st['aicc'] == true;
    });
  }

  /// Buang kapsul "WRT" di tepi layar: pintasan tombol Aksesibilitas bawaan Android milik layanan WRT AI.
  Future<void> _removeA11yShortcut() async {
    final r = await NativeBridge.a11yShortcut();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (r['present'] != true) {
      messenger?.showSnackBar(const SnackBar(
        content: Text(
            'WRT tidak terdaftar sebagai pintasan Aksesibilitas. Kapsul itu mungkin dari fitur HP lain '
            '(mis. sidebar pintar atau gelembung); lepas dari pengaturan fitur tersebut.'),
        duration: Duration(seconds: 5),
      ));
      return;
    }
    if (r['removed'] == true) {
      messenger?.showSnackBar(const SnackBar(
        content: Text('Tombol "WRT" di tepi layar sudah dibuang.'),
      ));
      return;
    }
    // Android tidak mengizinkan app membuangnya sendiri tanpa izin khusus: arahkan ke jalur resmi.
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Lepas tombol "WRT" di tepi layar'),
        content: const SingleChildScrollView(
          child: Text(
            'Kapsul itu pintasan Aksesibilitas bawaan Android. Aplikasi tidak bisa menghapusnya sendiri, '
            'jadi lepas dari pengaturannya:\n\n'
            '1. Ketuk "Buka Aksesibilitas".\n'
            '2. Pilih "WRT AI (baca layar)".\n'
            '3. Buka "Pintasan" lalu matikan pintasan tombol (jangan matikan layanannya bila AICC dipakai).\n\n'
            'Fitur WRT lain tidak terpengaruh.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Nanti'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Buka Aksesibilitas'),
          ),
        ],
      ),
    );
    if (go == true) await NativeBridge.openAccessibilitySettings();
  }

  Future<void> _toggleAicc(bool v) async {
    await NativeBridge.setAicc(v);
    await _load();
  }

  Future<void> _enableA11y() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Izinkan AI membaca layar?'),
        content: const SingleChildScrollView(
          child: Text(
            'Agar AI bisa melihat web atau aplikasi yang sedang Anda buka, '
            'aktifkan layanan Aksesibilitas "WRT AI (baca layar)" di Pengaturan Android.\n\n'
            '• Layar dibaca hanya saat Anda mengirim pertanyaan ke AI.\n'
            '• Kolom kata sandi dan semua kolom isian tidak dibaca.\n'
            '• Teks yang terbaca (alamat, judul, isi layar) dikirim ke provider AI yang dipilih '
            'beserta pertanyaan Anda. Jangan gunakan di layar berisi data rahasia.\n'
            '• Matikan kapan saja lewat saklar "Tombol Tanya AI" di Pengaturan atau lewat Pengaturan Aksesibilitas.\n\n'
            'Android 13+ bisa menahan izin ini untuk app dari luar Play Store: bila tombolnya '
            'abu-abu, buka Info aplikasi WRT → menu ⋮ → "Izinkan setelan terbatas".',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Buka Pengaturan'),
          ),
        ],
      ),
    );
    if (ok == true) await NativeBridge.openAccessibilitySettings();
  }

  Future<void> _toggleFloat(bool v) async {
    if (v) {
      if (!await NativeBridge.canDrawOverlays()) {
        if (!mounted) return;
        // Android 13+ bisa mengunci izin ini (abu-abu) untuk APK di luar Play Store.
        // Aplikasi tidak bisa membukanya sendiri; panduan ini membantu pengguna
        // membukanya lewat jalur resmi Android.
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Izinkan tampil di atas aplikasi lain'),
            content: const SingleChildScrollView(
              child: Text(
                'Tombol melayang (W Engine dan AI) butuh izin ini.\n\n'
                '1. Ketuk "Buka pengaturan".\n'
                '2. Jika tombol izinnya abu-abu (Dinonaktifkan), buka Info aplikasi WRT, '
                'lalu menu ⋮ → "Izinkan setelan terbatas". Kembali ke halaman tadi.\n'
                '3. Nyalakan "Izinkan ditampilkan di atas aplikasi lain".\n'
                '4. Kembali ke WRT dan nyalakan tombol melayang lagi.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Nanti'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Buka pengaturan'),
              ),
            ],
          ),
        );
        if (go == true) await NativeBridge.requestOverlayPermission();
        return;
      }
      await NativeBridge.startOverlay();
    } else {
      await NativeBridge.stopOverlay();
    }
    await Future.delayed(const Duration(milliseconds: 400));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Column(
      children: [
        SpringSwitchListTile(
          secondary: const Icon(Icons.visibility_outlined),
          title: const Text('Baca layar & halaman'),
          subtitle: const Text(
              'AI boleh membaca web/aplikasi yang terbuka, hanya saat Anda bertanya'),
          value: state.aiReadScreen,
          onChanged: state.setAiReadScreen,
        ),
        if (state.aiReadScreen)
          ListTile(
            leading: Icon(_a11y ? Icons.check_circle : Icons.lock_outline),
            title: const Text('Izin Aksesibilitas "WRT AI"'),
            subtitle: Text(_a11y
                ? 'Aktif: AI bisa membaca aplikasi lain.'
                : 'Belum aktif. Dibutuhkan untuk membaca web/aplikasi di luar WRT.'),
            trailing: _a11y
                ? null
                : FilledButton.tonal(
                    onPressed: _enableA11y,
                    child: const Text('Aktifkan'),
                  ),
          ),
        SpringSwitchListTile(
          secondary: const CopilotMascot(size: 30),
          title: const Text('Mode Agen: AI boleh mengoperasikan layar'),
          subtitle: const Text(
              'AI bisa mengetuk, mengisi, dan menggulir di WRT Web dan aplikasi lain. '
              'Tiap langkah menunggu persetujuan Anda. Kolom kata sandi tidak pernah '
              'disentuh; pengaturan sistem dan pemasang hanya lewat Mode Pengaturan.'),
          value: state.aiAgent,
          onChanged: state.aiReadScreen ? state.setAiAgent : null,
        ),
        if (state.aiAgent)
          SpringSwitchListTile(
            secondary: const Icon(Icons.bolt_outlined),
            title: const Text('Jalankan langkah aman otomatis'),
            subtitle: const Text(
                'Tanpa tanya tiap langkah. Langkah sensitif (bayar, kirim, hapus, '
                'login, instal, dll.) tetap selalu ditanya. Maksimal 20 langkah per tugas.'),
            value: state.aiAgentAuto,
            onChanged: state.setAiAgentAuto,
          ),
        if (state.aiAgent)
          SpringSwitchListTile(
            secondary: const Icon(Icons.admin_panel_settings_outlined),
            title: const Text('Mode Pengaturan: AI boleh membuka pengaturan HP'),
            subtitle: const Text(
                'AI boleh mengoperasikan pengaturan Android, izin, dan pemasang APK. '
                'SETIAP langkah menunggu persetujuan Anda (mode otomatis dimatikan). '
                'Play Store, SystemUI, dan kolom kata sandi tetap tertutup.'),
            value: state.aiAgentSettings,
            onChanged: (v) async {
              if (!v) {
                await state.setAiAgentSettings(false);
                return;
              }
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  scrollable: true,
                  title: const Text('Nyalakan Mode Pengaturan?'),
                  content: const Text(
                    'AI akan bisa mengetuk di layar pengaturan HP, izin aplikasi, dan '
                    'pemasang APK. Tiap langkah muncul sebagai permintaan dan tidak jalan '
                    'sebelum Anda menekan Izinkan. Baca tiap permintaan dengan teliti: '
                    'isi layar berasal dari aplikasi pihak ketiga dan bisa memuat teks '
                    'yang mencoba menyuruh AI. Tolak langkah yang tidak Anda minta.',
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Nyalakan')),
                  ],
                ),
              );
              if (ok == true) await state.setAiAgentSettings(true);
            },
          ),
        SpringSwitchListTile(
          secondary: const Icon(Icons.bubble_chart_outlined),
          title: const Text('Tombol melayang (W Engine & AI)'),
          subtitle: const Text(
              'Badge W Engine (nama perangkat dan sinyal) tampil hanya di luar WRT, plus satu tombol AICC '
              'di atas web dan aplikasi lain (ketuk → PIN → kolom chat). On/off AI diatur dari saklar '
              '"Tombol Tanya AI" di atas'),
          value: _floatOn,
          onChanged: _toggleFloat,
        ),
        ListTile(
          leading: const Icon(Icons.highlight_off),
          title: const Text('Buang tombol "WRT" di tepi layar'),
          subtitle: const Text(
              'Kapsul "WRT" yang melayang di luar aplikasi dan tidak bereaksi saat diketuk adalah pintasan '
              'Aksesibilitas bawaan Android, bukan tombol WRT. Ketuk untuk membuangnya.'),
          onTap: _removeA11yShortcut,
        ),
        // Saklar AICC: logo AiC-C sebagai ikon, bukan teks.
        SpringSwitchListTile(
          secondary: const SizedBox(width: 76, child: AiccLogo(height: 30)),
          title: const Text('Agen pengendali HP'),
          subtitle: const Text(
              'Izinkan AI mengerjakan tugas di HP lewat profil di panel samping (dikunci PIN). '
              'Mematikan saklar ini langsung menghentikan agen yang sedang berjalan.'),
          value: _aicc,
          onChanged: _toggleAicc,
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
        scrollable: true,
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
        SpringSwitchListTile(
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
        scrollable: true,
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


/// Tema W-Enggine di luar WRT (kapsul, kolom rinci, menu dan panel AICC). Disimpan di native; kapsul yang sedang
/// tampil berganti dalam satu detik. "Ikut WRT" memakai tema aplikasi di atas.
class _OverlayThemeTile extends StatefulWidget {
  const _OverlayThemeTile();

  @override
  State<_OverlayThemeTile> createState() => _OverlayThemeTileState();
}

class _OverlayThemeTileState extends State<_OverlayThemeTile> {
  String _mode = 'wrt';

  static const _desc = {
    'wrt': 'Mengikuti tema yang dipilih di aplikasi WRT.',
    'system': 'Mengikuti mode gelap/terang Android.',
    'dark': 'Selalu gelap.',
    'light': 'Selalu terang.',
  };

  @override
  void initState() {
    super.initState();
    NativeBridge.overlayTheme().then((m) {
      if (mounted) setState(() => _mode = m);
    });
  }

  Future<void> _pick(String m) async {
    setState(() => _mode = m);
    final saved = await NativeBridge.setOverlayTheme(m);
    if (mounted) setState(() => _mode = saved);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: const Icon(Icons.contrast),
          title: const Text('Tema W Engine'),
          subtitle: Text('Kapsul dan kolom W Engine di luar WRT. ${_desc[_mode]}'),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'wrt', label: Text('Ikut WRT')),
              ButtonSegment(value: 'system', label: Text('Sistem')),
              ButtonSegment(value: 'dark', label: Text('Gelap')),
              ButtonSegment(value: 'light', label: Text('Terang')),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => _pick(s.first),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}


/// Efek partikel (atom) di latar kolom W-Enggine. Otomatis mati saat penghemat baterai Android menyala.
class _OverlayParticleTile extends StatefulWidget {
  const _OverlayParticleTile();

  @override
  State<_OverlayParticleTile> createState() => _OverlayParticleTileState();
}

class _OverlayParticleTileState extends State<_OverlayParticleTile> {
  String _mode = 'full';

  static const _desc = {
    'off': 'Tanpa animasi di latar kolom.',
    'saver': 'Partikel lebih sedikit dan lebih pelan; hemat baterai.',
    'full': 'Atom lengkap: inti, tiga orbit, dan partikel melayang.',
  };

  @override
  void initState() {
    super.initState();
    NativeBridge.particleMode().then((m) {
      if (mounted) setState(() => _mode = m);
    });
  }

  Future<void> _pick(String m) async {
    setState(() => _mode = m);
    final saved = await NativeBridge.setParticleMode(m);
    if (mounted) setState(() => _mode = saved);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: const Icon(Icons.blur_on),
          title: const Text('Efek partikel W Engine'),
          subtitle: Text('${_desc[_mode]} Mati otomatis saat penghemat baterai menyala.'),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'off', label: Text('Mati')),
              ButtonSegment(value: 'saver', label: Text('Hemat')),
              ButtonSegment(value: 'full', label: Text('Penuh')),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => _pick(s.first),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
