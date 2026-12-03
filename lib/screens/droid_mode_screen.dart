
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/app_info.dart';
import '../providers/app_state.dart';
import '../services/app_service.dart';
import '../services/native_bridge.dart';
import '../widgets/app_tile.dart';
import '../widgets/empty_state.dart';
import '../services/session_status.dart';
import 'location_screen.dart';

/// Fitur WRT Droid: kolom APK terinstal → klik jalankan → sistem overlay / mock location.
class DroidModeScreen extends StatefulWidget {
  const DroidModeScreen({super.key});

  @override
  State<DroidModeScreen> createState() => _DroidModeScreenState();
}

class _DroidModeScreenState extends State<DroidModeScreen> {
  final _searchController = TextEditingController();
  bool _overlayActive = false;
  bool _mockActive = false;
  String _locStatus = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      context.read<AppState>().setAppSearch(_searchController.text);
    });
    _refreshNative();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refreshNative() async {
    try {
      final mock = await NativeBridge.mockLocationStatus();
      final ov = await NativeBridge.overlayActive();
      if (!mounted) return;
      setState(() {
        _mockActive = mock['active'] == true;
        _overlayActive = ov;
        _locStatus = mock['status']?.toString() ?? '';
      });
    } catch (_) {}
  }

  Future<void> _launchApp(AppInfoModel app) async {
    final state = context.read<AppState>();
    await SessionStatus.showFloating(mode: 'droid', state: state);
    final ok = await AppService.launchApp(app.packageName);
    if (!mounted) return;
    state.setStatus(
      ok ? 'Membuka ${app.name}…' : 'Gagal membuka ${app.name}',
    );
    await _refreshNative();
  }

  void _onAppLongPress(AppInfoModel app) {
    final state = context.read<AppState>();
    final isFav = state.favoritePackages.contains(app.packageName);
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: app.icon != null && app.icon!.isNotEmpty
                    ? Image.memory(app.icon!, width: 40, height: 40)
                    : const Icon(Icons.apps),
                title: Text(app.name),
                subtitle: Text(app.packageName),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: const Text('Jalankan APK'),
                onTap: () {
                  Navigator.pop(ctx);
                  _launchApp(app);
                },
              ),
              ListTile(
                leading: Icon(isFav ? Icons.star : Icons.star_border),
                title: Text(isFav ? 'Hapus dari favorit' : 'Tambah ke favorit'),
                onTap: () {
                  Navigator.pop(ctx);
                  state.toggleFavoritePackage(app.packageName);
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy),
                title: const Text('Salin package name'),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: app.packageName));
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _toggleOverlay() async {
    try {
      if (_overlayActive) {
        await NativeBridge.stopOverlay();
      } else {
        final can = await NativeBridge.canDrawOverlays();
        if (!can) {
          await NativeBridge.requestOverlayPermission();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Izinkan overlay, lalu aktifkan lagi'),
              ),
            );
          }
          await _refreshNative();
          return;
        }
        await NativeBridge.startOverlay();
      }
      await Future.delayed(const Duration(milliseconds: 250));
      await _refreshNative();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.tertiaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(Icons.android, color: theme.colorScheme.tertiary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'WRT Droid',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'Kolom = APK terinstal → ketuk Jalankan → aktifkan overlay / mock location',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // System toggles
              Row(
                children: [
                  Expanded(
                    child: FilterChip(
                      avatar: Icon(
                        _overlayActive ? Icons.layers : Icons.layers_outlined,
                        size: 18,
                      ),
                      label: Text(_overlayActive ? 'Overlay ON' : 'Overlay'),
                      selected: _overlayActive,
                      onSelected: (_) => _toggleOverlay(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilterChip(
                      avatar: Icon(
                        _mockActive ? Icons.gps_fixed : Icons.gps_not_fixed,
                        size: 18,
                      ),
                      label: Text(_mockActive ? 'Lokasi ON' : 'Lokasi'),
                      selected: _mockActive,
                      onSelected: (_) {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const LocationScreen(),
                          ),
                        ).then((_) => _refreshNative());
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh, size: 20),
                    tooltip: 'Muat ulang status',
                    onPressed: _refreshNative,
                  ),
                ],
              ),
              if (_locStatus.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _locStatus,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: 'Cari aplikasi…',
                  prefixIcon: const Icon(Icons.apps),
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchController.clear();
                            state.setAppSearch('');
                          },
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(
                    'Kolom APK',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (state.favoritePackages.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('${state.favoritePackages.length} favorit'),
                      avatar: const Icon(Icons.star, size: 14),
                    ),
                  ],
                  const Spacer(),
                  if (state.loadingApps)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Text(
                      '${state.filteredApps.length}/${state.installedApps.length}',
                      style: theme.textTheme.bodySmall,
                    ),
                  IconButton(
                    icon: const Icon(Icons.refresh, size: 20),
                    onPressed:
                        state.loadingApps ? null : () => state.refreshApps(),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (state.errorMessage != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              state.errorMessage!,
              style: TextStyle(color: theme.colorScheme.error, fontSize: 13),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => state.refreshApps(),
            child: state.loadingApps
                ? ListView(
                    children: const [
                      SizedBox(height: 100),
                      Center(child: CircularProgressIndicator()),
                    ],
                  )
                : state.filteredApps.isEmpty
                    ? ListView(
                        children: [
                          SizedBox(
                            height: 260,
                            child: EmptyState(
                              icon: Icons.apps_outage,
                              title: state.installedApps.isEmpty
                                  ? 'Tidak ada aplikasi ditemukan'
                                  : 'Tidak ada yang cocok',
                              subtitle: state.installedApps.isEmpty
                                  ? 'Muat ulang daftar APK.'
                                  : 'Coba kata kunci lain.',
                              action: FilledButton.tonal(
                                onPressed: () => state.refreshApps(),
                                child: const Text('Muat ulang'),
                              ),
                            ),
                          ),
                        ],
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 88),
                        physics: const AlwaysScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: 0.82,
                        ),
                        itemCount: state.filteredApps.length,
                        itemBuilder: (context, i) {
                          final app = state.filteredApps[i];
                          return AppTile(
                            app: app,
                            isFavorite: state.favoritePackages
                                .contains(app.packageName),
                            onTap: () => _launchApp(app),
                            onLongPress: () => _onAppLongPress(app),
                          );
                        },
                      ),
          ),
        ),
        if (state.statusMessage != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              state.statusMessage!,
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }
}
