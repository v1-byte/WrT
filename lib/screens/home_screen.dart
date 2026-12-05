
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/native_bridge.dart';
import '../services/prefs_keys.dart';
import '../services/readiness.dart';
import '../services/readiness_loader.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive.dart';
import 'readiness_screen.dart';
import '../providers/app_state.dart';
import '../widgets/copilot_sheet.dart';
import '../widgets/help_sheet.dart';
import '../widgets/brand_icons.dart';
import 'device_profile_screen.dart';
import 'features_screen.dart';
import 'droid_mode_screen.dart';
import 'settings_screen.dart';
import 'web_mode_screen.dart';

/// Shell APK WRT: dua fitur — WRT Web | WRT Droid.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _index = 0;
  int _missing = 0; // langkah wajib kesiapan yang belum beres

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowReadiness());
    _loadMissing();
    NativeBridge.onFloatAction = _onFloatAction;
    NativeBridge.getInitialFloatAction().then((a) {
      if (a != null) _onFloatAction(a);
    });
  }

  /// Tombol AI di panel melayang: buka Kopilot. Lewat Flutter agar memakai
  /// pengaturan dan API key yang sama dengan tombol di layar utama.
  void _onFloatAction(String action) {
    if (!mounted) return;
    if (action == 'copilot') {
      if (!context.read<AppState>().copilotEnabled) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Kopilot AI belum aktif. Nyalakan di Pengaturan → Kopilot AI.'),
        ));
        return;
      }
      showCopilotSheet(context);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadMissing();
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

  void _openFeatures() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const FeaturesScreen()),
    );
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
        leadingWidth: 64,
        leading: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Image.asset(
            'assets/wrt_logo.png',
            color: theme.colorScheme.onSurface,
            colorBlendMode: BlendMode.srcIn,
            semanticLabel: 'Logo WRT',
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('WRT'),
            Text(
              _index == 0 ? 'WRT Web · buka situs' : 'WRT Droid · jalankan aplikasi',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          if (app.deviceProfile.isComplete)
            IconButton(
              tooltip: 'Profil aktif: ${app.deviceProfile.name}',
              icon: const FloatingSatelliteIcon(),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DeviceProfileScreen()),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.help_outline),
            tooltip: 'Bantuan: cara memakai',
            onPressed: () => showHelpSheet(
              context,
              webMode: _index == 0,
              onOpenFeatures: _openFeatures,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.apps),
            tooltip: 'Semua fitur',
            onPressed: _openFeatures,
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Pengaturan',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
            },
          ),
        ],
      ),
      body: _buildBody(context),
      floatingActionButton: app.copilotEnabled
          ? FloatingActionButton.extended(
              tooltip: 'Tanya Kopilot AI',
              onPressed: () => showCopilotSheet(context),
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Tanya AI'),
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
            child: IndexedStack(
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
