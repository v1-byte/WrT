
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/app_info.dart';
import '../providers/app_state.dart';
import '../services/app_service.dart';
import '../services/apply_profile.dart';
import '../services/native_bridge.dart';
import '../widgets/gear_boot.dart';
import '../widgets/launch_boot.dart';
import '../widgets/shimmer.dart';
import 'apk_screen.dart';
import '../widgets/mood.dart';
import '../widgets/profile_summary.dart';
import '../widgets/app_tile.dart';
import '../widgets/empty_state.dart';
import '../services/session_status.dart';
import '../widgets/mock_location_badge.dart';

/// Fitur WRT Droid: kolom APK terinstal → klik jalankan → sistem overlay / mock location.
class DroidModeScreen extends StatefulWidget {
  const DroidModeScreen({super.key});

  @override
  State<DroidModeScreen> createState() => _DroidModeScreenState();
}

class _DroidModeScreenState extends State<DroidModeScreen>
    with WidgetsBindingObserver {
  final _searchController = TextEditingController();
  bool _overlayPermissionPending = false;

  /// Overlay status atau lokasi tiruan sedang hidup (dibaca dari native).
  /// Dipakai untuk mengatur kecepatan putar roda gigi di banner.
  bool _nativeActive = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _searchController.addListener(() {
      context.read<AppState>().setAppSearch(_searchController.text);
    });
    _startPolling();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _onAppResumed();
      _startPolling();
    } else {
      _poll?.cancel();
      _poll = null;
    }
  }

  void _startPolling() {
    _poll?.cancel();
    _pollNative();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      // Tab Droid tidak terlihat: lewati agar hemat baterai.
      if (!mounted || !TickerMode.of(context)) return;
      _pollNative();
    });
  }

  Future<void> _pollNative() async {
    var active = false;
    try {
      final mock = await NativeBridge.mockLocationStatus();
      final overlay = await NativeBridge.overlayActive();
      active = mock['active'] == true || overlay;
    } catch (_) {
      // Tanpa platform native (mis. di tes): anggap siaga.
    }
    if (mounted && active != _nativeActive) {
      setState(() => _nativeActive = active);
    }
  }

  Future<void> _onAppResumed() async {
    if (_overlayPermissionPending) {
      _overlayPermissionPending = false;
      try {
        if (await NativeBridge.canDrawOverlays()) {
          await NativeBridge.startOverlay();
          await NativeBridge.requestIgnoreBattery();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Izin aktif — panel status sudah dinyalakan')),
            );
          }
        }
      } catch (_) {}
    }
  }

  /// Penerapan WAJIB sebelum aplikasi dibuka (gagal tertutup).
  /// Aplikasi TIDAK dibuka bila: profil custom belum siap, lokasi tiruan belum
  /// aktif (aplikasi akan melihat lokasi asli), ATAU IP jaringan ponsel yang
  /// dilihat aplikasi tidak cocok dengan IP / lokasi custom. true = boleh dibuka.
  Future<bool> _autoApplyBeforeLaunch(AppState state, AppInfoModel app) async {
    final d = state.deviceProfile;
    if (!customProfileReady(d)) {
      await showProfileRequired(
        context,
        title: 'Profil custom wajib',
        body: d.isComplete
            ? 'Koordinat lokasi custom belum ditemukan. Simpan ulang lokasi '
                'di Setting profil, lalu buka ${app.name} lagi.'
            : '${app.name} hanya dibuka dengan lokasi dan IP custom. Isi nama '
                'HP, IP, lokasi, dan email di Setting profil dulu.',
      );
      return false;
    }
    final report = await state.applyDeviceProfileEverywhere();
    if (!mounted) return false;
    // Butir IP dan VPN yang belum beres sama-sama menahan pembukaan aplikasi.
    final ipIssues = report.items
        .where((i) =>
            (i.target == kDeviceExitTarget || i.target == kDeviceVpnTarget) &&
            i.status == ApplyStatus.needsAction)
        .toList();
    if (report.gpsActive && ipIssues.isEmpty) return true;
    final todo = report.items.where((i) => i.status == ApplyStatus.needsAction);
    final hint = todo.isEmpty ? '' : ' ${todo.first.detail}';
    final body = !report.gpsActive
        ? '${app.name} tidak dibuka karena akan melihat lokasi asli ponsel.$hint'
        : '${app.name} tidak dibuka karena IP jaringan ponsel belum sama '
            'dengan IP custom. ${ipIssues.map((i) => i.detail).join(' ')}';
    await showProfileRequired(
      context,
      title: report.gpsActive
          ? 'IP belum sesuai profil custom'
          : 'Lokasi tiruan belum aktif',
      body: body,
    );
    return false;
  }

  Future<void> _launchApp(AppInfoModel app) async {
    final state = context.read<AppState>();
    if (!await _autoApplyBeforeLaunch(state, app)) return;
    if (!mounted) return;
    // Efek boot mini (null bila "Hapus animasi"): ikon + log singkat, lalu buka.
    final boot = LaunchBoot.show(context, appName: app.name, icon: app.icon);
    await boot?.play();
    if (!mounted) {
      boot?.close();
      return;
    }
    bool ok;
    try {
      await SessionStatus.showFloating(mode: 'droid', state: state);
      ok = await AppService.launchApp(app.packageName);
    } finally {
      // Selalu dicabut, termasuk bila ada galat, agar layar tidak tertutup.
      boot?.close();
    }
    _pollNative();
    if (!mounted) return;
    state.setStatus(
      ok
          ? 'Membuka ${app.name}…'
          : 'Gagal membuka ${app.name}. Coba buka dari layar utama Android.',
    );
  }

  void _onAppLongPress(AppInfoModel app) {
    final state = context.read<AppState>();
    final isFav = state.favoritePackages.contains(app.packageName);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: app.icon != null && app.icon!.isNotEmpty
                    ? Image.memory(app.icon!, width: 40, height: 40, filterQuality: FilterQuality.high,)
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
                leading: const Icon(Icons.android),
                title: const Text('Baca APK'),
                subtitle: const Text('Izin, sertifikat, komponen, dan URL dari paket ini'),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ApkScreen(initial: app),
                  ));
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
          )),
        );
      },
    );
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
              GearBootBanner(
                title: 'WRT Droid',
                body: 'Ketuk gambar aplikasi untuk membukanya. Nyalakan panel status atau lokasi tiruan bila diperlukan.',
                background: theme.colorScheme.tertiaryContainer,
                accent: theme.colorScheme.tertiary,
                accent2: theme.colorScheme.primary,
                foreground: theme.colorScheme.onTertiaryContainer,
                // Pelan saat siaga, cepat saat overlay / lokasi tiruan hidup,
                // tersendat merah saat ada galat.
                mood: moodForDroid(
                  hasError: state.errorMessage != null,
                  nativeActive: _nativeActive,
                ),
                errorLine: state.errorMessage,
              ),
              const SizedBox(height: 12),
              ],
              const MockLocationBadge(),
              const ProfileSummary(),
              const SizedBox(height: 8),
              TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: 'Cari nama atau paket…',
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
                  Flexible(
                    child: Text(
                      'Aplikasi di ponsel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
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
                  PopupMenuButton<AppSortMode>(
                    tooltip: 'Urutkan',
                    icon: const Icon(Icons.sort),
                    initialValue: state.appSort,
                    onSelected: (m) => state.setAppSort(m),
                    itemBuilder: (_) => [
                      for (final m in AppSortMode.values)
                        PopupMenuItem(
                          value: m,
                          child: Row(children: [
                            Icon(m == state.appSort
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                                size: 18),
                            const SizedBox(width: 10),
                            Text(m.label),
                          ]),
                        ),
                    ],
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.refresh),
                    tooltip: 'Muat ulang daftar aplikasi',
                    onPressed:
                        state.loadingApps ? null : () => state.refreshApps(),
                  ),
                ],
              ),
              Text(
                'Ketuk = buka aplikasi · Tahan lama = pilihan lain (termasuk Baca APK)',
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
                ? AppGridSkeleton(
                    // Sama dengan tinggi kotak di grid asli di bawah.
                    mainAxisExtent:
                        MediaQuery.textScalerOf(context).scale(32) + 96,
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
                    : _FadeInOnce(
                        child: GridView.builder(
                        // 150: sisakan ruang agar orb AI tidak menutupi baris terakhir.
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 150),
                        physics: const AlwaysScrollableScrollPhysics(),
                        gridDelegate:
                            SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          // Tinggi mengikuti ukuran font: aspek tetap memotong nama aplikasi di font besar.
                          mainAxisExtent:
                              MediaQuery.textScalerOf(context).scale(32) + 96,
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

/// Memudar masuk sekali saat pertama dibangun (daftar aplikasi selesai
/// dimuat setelah kerangka shimmer). Tanpa animasi bila "Hapus animasi".
class _FadeInOnce extends StatelessWidget {
  final Widget child;
  const _FadeInOnce({required this.child});

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: reduced ? 1 : 0, end: 1),
      duration: reduced ? Duration.zero : const Duration(milliseconds: 320),
      curve: Curves.easeOut,
      builder: (context, v, child) => Opacity(opacity: v, child: child),
      child: child,
    );
  }
}
