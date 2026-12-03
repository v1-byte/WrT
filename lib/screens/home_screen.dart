
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../widgets/copilot_sheet.dart';
import 'audit_screen.dart';
import 'droid_mode_screen.dart';
import 'history_screen.dart';
import 'location_screen.dart';
import 'settings_screen.dart';
import 'web_mode_screen.dart';

/// Shell APK WRT: dua fitur — WRT Web | WRT Droid.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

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
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('WRT'),
            Text(
              _index == 0 ? 'Mode: WRT Web' : 'Mode: WRT Droid',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.my_location_outlined),
            tooltip: 'Lokasi & Overlay',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const LocationScreen()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.security_outlined),
            tooltip: 'Audit',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AuditScreen()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'Riwayat',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const HistoryScreen()),
              );
            },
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
      body: IndexedStack(
        index: _index,
        children: const [
          WebModeScreen(),
          DroidModeScreen(),
        ],
      ),
      floatingActionButton: app.copilotEnabled
          ? FloatingActionButton(
              tooltip: 'Kopilot AI',
              onPressed: () => showCopilotSheet(context),
              child: const Icon(Icons.auto_awesome),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          setState(() => _index = i);
          context.read<AppState>().setStatus(null);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.language_outlined),
            selectedIcon: Icon(Icons.language),
            label: 'WRT Web',
          ),
          NavigationDestination(
            icon: Icon(Icons.android_outlined),
            selectedIcon: Icon(Icons.android),
            label: 'WRT Droid',
          ),
        ],
      ),
    );
  }
}
