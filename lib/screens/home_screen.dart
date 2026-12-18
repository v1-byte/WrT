
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/updater.dart';
import '../utils/app_version.dart';
import 'update_screen.dart';
import '../services/native_bridge.dart';
import '../services/prefs_keys.dart';
import '../services/readiness.dart';
import '../services/readiness_loader.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive.dart';
import 'readiness_screen.dart';
import '../providers/app_state.dart';
import '../widgets/copilot_sheet.dart';
import '../widgets/pro_icons.dart';
import '../widgets/brand_icons.dart';
import '../widgets/tab_transition.dart';
import 'droid_mode_screen.dart';
import 'settings_screen.dart';
import 'web_mode_screen.dart';

/// Kecepatan nyata agregat perangkat (RX/TX), diperbarui tiap detik.
class _CompactNetworkSpeed extends StatefulWidget {
  const _CompactNetworkSpeed();
  @override
  State<_CompactNetworkSpeed> createState() => _CompactNetworkSpeedState();
}

class _CompactNetworkSpeedState extends State<_CompactNetworkSpeed> {
  Timer? _timer;
  int? _rx;
  int? _tx;
  int _down = 0;
  int _up = 0;
  @override
  void initState() {
    super.initState();
    _sample();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _sample());
  }
  Future<void> _sample() async {
    final c = await NativeBridge.trafficCounters();
    final rx = c['rx'] ?? 0;
    final tx = c['tx'] ?? 0;
    if (!mounted) return;
    setState(() {
      if (_rx != null && rx >= _rx!) _down = rx - _rx!;
      if (_tx != null && tx >= _tx!) _up = tx - _tx!;
      _rx = rx;
      _tx = tx;
    });
  }
  String _rate(int bytes) => bytes < 1024 ? '$bytes B/s' : '${(bytes / 1024).toStringAsFixed(0)} KB/s';
  @override
  void dispose() { _timer?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Text(
    '↓ ${_rate(_down)}  ↑ ${_rate(_up)}',
    style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    maxLines: 1, overflow: TextOverflow.ellipsis,
  );
}

/// Shell APK WRT: dua fitur — WRT Web | WRT Droid.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _index = 0;
  int _missing = 0; // langkah wajib kesiapan yang belum beres
  bool _checkingForUpdate = false;
  bool _startupFlowComplete = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _maybeShowReadiness();
      if (mounted) {
        _startupFlowComplete = true;
        _checkGitHubRelease();
      }
    });
    _loadMissing();
    NativeBridge.onFloatAction = _onFloatAction;
    NativeBridge.getInitialFloatAction().then((a) {
      if (a != null) _onFloatAction(a);
    });
  }

  /// Tombol AI di panel melayang: buka Kopilot dari sisi tempat tombol itu berada.
  /// Lewat Flutter agar memakai pengaturan dan API key yang sama dengan tombol di layar utama.
  void _onFloatAction(String action) {
    if (!mounted) return;
    final side = copilotSideOfFloatAction(action);
    if (side == null) return;
    if (!context.read<AppState>().copilotEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Kopilot AI belum aktif. Nyalakan di Pengaturan → Kopilot AI.'),
      ));
      return;
    }
    showCopilotSheet(context, side: side);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadMissing();
      if (_startupFlowComplete) _checkGitHubRelease();
      // Saklar AI bisa diubah lewat tombol melayang saat app di latar belakang.
      context.read<AppState>().syncAiFromNative();
    }
  }

  Future<void> _checkGitHubRelease() async {
    if (_checkingForUpdate) return;
    _checkingForUpdate = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      final lastCheck = prefs.getInt(PrefsKeys.lastUpdateCheck);
      if (lastCheck != null &&
          now - lastCheck < const Duration(hours: 12).inMilliseconds) {
        return;
      }
      final repo = (prefs.getString(PrefsKeys.updateRepo) ?? kGithubRepo).trim();
      if (!validRepo(repo)) return;
      final release = await checkForUpdate(
        context.read<AppState>().routedFetcher,
        repo: repo,
        current: kAppVersion,
      );
      await prefs.setInt(
        PrefsKeys.lastUpdateCheck,
        DateTime.now().millisecondsSinceEpoch,
      );
      if (!mounted || release == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
        scrollable: true,
            title: const Text('Pembaruan WRT tersedia'),
            content: Text('${release.name} tersedia. Unduh dan verifikasi APK melalui WRT; Android tetap meminta konfirmasi pemasangan.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Nanti')),
              FilledButton(onPressed: () {
                Navigator.pop(dialogContext);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UpdateScreen()));
              }, child: const Text('Lihat pembaruan')),
            ],
          ),
        );
      });
    } catch (_) {
      // Pemeriksaan otomatis tidak mengganggu pemakaian saat offline/GitHub gagal.
    } finally {
      _checkingForUpdate = false;
    }
  }

  Future<void> _loadMissing() async {
    final n = readinessMissingRequired(await loadReadinessItems());
    if (mounted && n != _missing) setState(() => _missing = n);
  }

  /// Ceklis kesiapan tampil sekali saat pertama kali Home dibuka.
  Future<void> _maybeShowReadiness() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(PrefsKeys.readinessShown) ?? false) return;
    await prefs.setBool(PrefsKeys.readinessShown, true);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ReadinessScreen()),
    );
    _loadMissing();
  }

  void _select(int i) {
    setState(() => _index = i);
    context.read<AppState>().setStatus(null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final app = context.watch<AppState>();
    final hasShared = app.pendingSharedUrl?.isNotEmpty == true;
    if (hasShared && _index != 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _index = 0);
      });
    }
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        leadingWidth: 64,
        leading: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Image.asset(
            'assets/wrt_logo.png',
            color: theme.colorScheme.onSurface,
            colorBlendMode: BlendMode.srcIn,
            semanticLabel: 'Logo WRT',
           filterQuality: FilterQuality.high,
),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('WRT'),
            Text(
              _index == 0 ? 'WRT Web · buka situs' : 'WRT Droid · jalankan aplikasi',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const _CompactNetworkSpeed(),
          ],
        ),
        // Layar bersih: semua pengaturan (profil, jaringan, bantuan, fitur)
        // ada di Pengaturan. Tombol AI tetap melayang di bawah.
        actions: [
          ProIconButton(
            icon: Icons.settings_outlined,
            tooltip: 'Pengaturan',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
            },
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          _buildBody(context),
        ],
      ),
      // Orb AI (tanpa saklar on/off; itu ada di Pengaturan): klik membuka Kopilot
      // sebagai panel setinggi layar yang meluncur dari sisi kanan (bukan dock bawah).
      floatingActionButton: app.copilotEnabled
          ? AiOrbFab(
              onOpen: () => showCopilotSheet(context, side: CopilotSide.right),
            )
          : null,
      bottomNavigationBar: isMediumWidth(context)
          ? null
          : NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: _select,
              destinations: [
                NavigationDestination(
                  icon: const GlobeNavIcon(selected: false),
                  selectedIcon: const GlobeNavIcon(selected: true),
                  label: 'WRT Web',
                ),
                NavigationDestination(
                  icon: const AndroidGearNavIcon(selected: false),
                  selectedIcon: const AndroidGearNavIcon(selected: true),
                  label: 'WRT Droid',
                ),
              ],
            ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final pages = ContentWidth(
      maxWidth: 840,
      child: Column(
        children: [
          if (_missing > 0 && _index == 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.m, AppSpace.s, AppSpace.m, 0),
              child: AppCard(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Row(
                  children: [
                    const Icon(Icons.report_gmailerrorred_outlined),
                    const SizedBox(width: AppSpace.m),
                    Expanded(
                      child: Text('$_missing langkah persiapan belum selesai. Selesaikan agar lokasi tiruan berjalan stabil.'),
                    ),
                    TextButton(
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const ReadinessScreen()),
                        );
                        _loadMissing();
                      },
                      child: const Text('Selesaikan'),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: AnimatedIndexedStack(
              index: _index,
              children: const [
                WebModeScreen(),
                DroidModeScreen(),
              ],
            ),
          ),
        ],
      ),
    );
    if (!isMediumWidth(context)) return pages;
    return Row(
      children: [
        NavigationRail(
          selectedIndex: _index,
          onDestinationSelected: _select,
          extended: isWideWidth(context) && MediaQuery.sizeOf(context).width >= 1100,
          destinations: [
            NavigationRailDestination(
              icon: const GlobeNavIcon(selected: false),
              selectedIcon: const GlobeNavIcon(selected: true),
              label: const Text('WRT Web'),
            ),
            NavigationRailDestination(
              icon: const AndroidGearNavIcon(selected: false),
              selectedIcon: const AndroidGearNavIcon(selected: true),
              label: const Text('WRT Droid'),
            ),
          ],
        ),
        const VerticalDivider(width: 1),
        Expanded(child: pages),
      ],
    );
  }
}
