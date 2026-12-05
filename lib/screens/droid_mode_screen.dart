
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/app_info.dart';
import '../providers/app_state.dart';
import '../services/app_service.dart';
import '../services/apply_profile.dart';
import '../services/native_bridge.dart';
import '../widgets/app_tile.dart';
import '../widgets/apply_profile_button.dart';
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

  /// Penerapan otomatis sebelum aplikasi dibuka. Tanya dulu (gagal tertutup)
  /// bila: lokasi tiruan belum aktif (aplikasi melihat lokasi asli), ATAU
  /// lokasi aktif tetapi IP jaringan ponsel yang dilihat aplikasi tidak cocok
  /// dengan IP kunci / lokasi. true = boleh dibuka.
  Future<bool> _autoApplyBeforeLaunch(AppState state, AppInfoModel app) async {
    if (!state.autoApplyProfile || !state.deviceProfile.isComplete) return true;
    final report = await state.applyDeviceProfileEverywhere();
    if (!mounted) return false;
    await _refreshNative();
    final ipIssues = report.items
        .where((i) =>
            i.target == kDeviceExitTarget && i.status == ApplyStatus.needsAction)
        .toList();
    if (report.gpsActive && ipIssues.isEmpty) return true;
    if (!mounted) return false;
    final todo = report.items.where((i) => i.status == ApplyStatus.needsAction);
    final hint = todo.isEmpty ? '' : ' ${todo.first.detail}';
    final body = !report.gpsActive
        ? '${app.name} akan melihat lokasi asli ponsel bila dibuka sekarang.$hint'
        : '${app.name} akan melihat lokasi tiruan, tetapi IP jaringan ponsel '
            'belum sesuai. ${ipIssues.first.detail}';
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(report.gpsActive
            ? 'IP belum sesuai lokasi'
            : 'Lokasi tiruan belum aktif'),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Buka tetap'),
          ),
        ],
      ),
    );
    return go == true;
  }

  Future<void> _launchApp(AppInfoModel app) async {
    final state = context.read<AppState>();
    if (!await _autoApplyBeforeLaunch(state, app)) return;
    if (!mounted) return;
    await SessionStatus.showFloating(mode: 'droid', state: state);
    final ok = await AppService.launchApp(app.packageName);
    if (!mounted) return;
    state.setStatus(
      ok
          ? 'Membuka ${app.name}…'
          : 'Gagal membuka ${app.name}. Coba buka dari layar utama Android.',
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
                title: const Text('Buka aplikasi ini'),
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
                title: const Text('Salin nama paket'),
                subtitle: const Text('Kode teknis aplikasi, berguna untuk bantuan teknisi'),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: app.packageName));
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Nama paket disalin')),
                  );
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
                content: Text(
                    'Nyalakan izin "Tampil di atas aplikasi lain" untuk WRT, lalu kembali dan ketuk Panel status lagi',
                  ),
              ),
            );
          }
          await _refreshNative();
          return;
        }
        await NativeBridge.startOverlay();
        // Panel bisa dimatikan sistem saat WRT atau APK di latar belakang.
        // Minta pengecualian baterai (sekali, lewat dialog sistem) agar tetap hidup.
        await NativeBridge.requestIgnoreBattery();
      }
      await Future.delayed(const Duration(milliseconds: 250));
      await _refreshNative();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal: $e')),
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
              // Banner disembunyikan di layar pendek agar daftar aplikasi tetap luas
              if (MediaQuery.sizeOf(context).height >= 700) ...[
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
                            'Ketuk gambar aplikasi untuk membukanya. Nyalakan panel status atau lokasi tiruan bila diperlukan.',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ],
              SizedBox(
                width: double.infinity,
                child: const ApplyProfileButton(filled: false),
              ),
              const SizedBox(height: 8),
              // Tombol status: besar, berlabel, dan menyebut keadaannya
              IntrinsicHeight(
                child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _ToggleCard(
                      icon: _overlayActive ? Icons.layers : Icons.layers_outlined,
                      title: 'Panel status melayang',
                      hint: _overlayActive
                          ? 'Ketuk untuk mematikan'
                          : 'Ketuk untuk menyalakan',
                      on: _overlayActive,
                      onTap: _toggleOverlay,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ToggleCard(
                      icon: _mockActive ? Icons.gps_fixed : Icons.gps_not_fixed,
                      title: 'Lokasi tiruan',
                      hint: _mockActive
                          ? 'Ketuk untuk mengatur'
                          : 'Ketuk untuk memilih lokasi',
                      on: _mockActive,
                      onTap: () {
                        Navigator.of(context)
                            .push(
                              MaterialPageRoute(
                                builder: (_) => const LocationScreen(),
                              ),
                            )
                            .then((_) => _refreshNative());
                      },
                    ),
                  ),
                ],
                ),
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
                          tooltip: 'Hapus pencarian',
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
                    'Aplikasi di ponsel',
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
                    icon: const Icon(Icons.refresh),
                    tooltip: 'Muat ulang daftar aplikasi',
                    onPressed:
                        state.loadingApps ? null : () => state.refreshApps(),
                  ),
                ],
              ),
              Text(
                'Ketuk = buka aplikasi · Tahan lama = pilihan lain',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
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
                                  ? 'Tarik layar ke bawah atau tekan Muat ulang.'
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

/// Tombol status besar: ikon, nama fitur, keadaan (Menyala/Mati), dan petunjuk.
class _ToggleCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String hint;
  final bool on;
  final VoidCallback onTap;

  const _ToggleCard({
    required this.icon,
    required this.title,
    required this.hint,
    required this.on,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = on ? scheme.onPrimaryContainer : scheme.onSurface;
    return Semantics(
      button: true,
      label: '$title, ${on ? 'menyala' : 'mati'}. $hint',
      excludeSemantics: true,
      child: Material(
        color: on ? scheme.primaryContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 84),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(icon, color: fg),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: on ? scheme.primary : scheme.outlineVariant,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          on ? 'Menyala' : 'Mati',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: on ? scheme.onPrimary : scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                  Text(
                    hint,
                    style: theme.textTheme.bodySmall?.copyWith(color: fg),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
