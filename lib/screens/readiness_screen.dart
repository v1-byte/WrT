import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../services/native_bridge.dart';
import '../services/readiness.dart';
import '../services/readiness_loader.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/radar_scan.dart';

/// Ceklis kesiapan: Opsi pengembang, izin, dan pengecualian optimasi baterai
/// supaya mock GPS tidak dimatikan sistem. Status dimuat ulang saat kembali
/// dari layar pengaturan sistem.
class ReadinessScreen extends StatefulWidget {
  const ReadinessScreen({super.key});

  @override
  State<ReadinessScreen> createState() => _ReadinessScreenState();
}

class _ReadinessScreenState extends State<ReadinessScreen> with WidgetsBindingObserver {
  List<ReadinessItem>? _items;
  int _sdk = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final items = await loadReadinessItems();
    final st = await NativeBridge.readinessStatus();
    if (!mounted) return;
    setState(() {
      _items = items;
      _sdk = (st['sdk'] as num?)?.toInt() ?? 0;
    });
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _act(ReadinessItem it) async {
    switch (it.id) {
      case ReadinessId.devOptions:
        _snack('Bila menu tidak ada: Pengaturan → Tentang ponsel → ketuk Nomor versi 7 kali.');
        await NativeBridge.openDeveloperSettings();
      case ReadinessId.mockApp:
        _snack('Pilih "Pilih aplikasi lokasi tiruan" → WRT.');
        await NativeBridge.openDeveloperSettings();
      case ReadinessId.notifications:
        await NativeBridge.openNotificationSettings();
      case ReadinessId.battery:
        await NativeBridge.requestIgnoreBattery();
      case ReadinessId.locationPermission:
        try {
          await Geolocator.requestPermission();
        } catch (_) {}
        await _refresh();
      case ReadinessId.overlay:
        await NativeBridge.requestOverlayPermission();
      case ReadinessId.webViewProxy:
        _snack('Perbarui "Android System WebView" (atau Chrome) lewat Play Store.');
    }
  }

  Future<void> _addTile() async {
    final ok = await NativeBridge.requestAddTile();
    if (!mounted) return;
    _snack(ok
        ? 'Tile "Lokasi WRT" ditambahkan'
        : 'Tarik panel Pengaturan cepat → ikon pensil → tambahkan "Lokasi WRT".');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _items;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Persiapan ponsel'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Periksa ulang',
            onPressed: _refresh,
          ),
        ],
      ),
      body: SafeArea(
        child: items == null
            ? const Center(child: CircularProgressIndicator())
            : ContentWidth(
                child: ListView(
                  padding: const EdgeInsets.all(AppSpace.m),
                  children: [
                    _Summary(items: items),
                    const SizedBox(height: AppSpace.m),
                    for (final it in items) ...[
                      _ItemCard(item: it, onAction: () => _act(it)),
                      const SizedBox(height: AppSpace.s),
                    ],
                    const SectionTitle('Kendali cepat'),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            const Icon(Icons.toggle_on_outlined),
                            const SizedBox(width: AppSpace.m),
                            Expanded(
                              child: Text('Tile Pengaturan cepat "Lokasi WRT"',
                                  style: theme.textTheme.titleSmall),
                            ),
                          ]),
                          const SizedBox(height: AppSpace.s),
                          const Text(
                            'Satu ketukan menyalakan atau mematikan lokasi tiruan di '
                            'titik terakhir, tanpa membuka aplikasi.',
                          ),
                          const SizedBox(height: AppSpace.s),
                          OutlinedButton.icon(
                            onPressed: _addTile,
                            icon: const Icon(Icons.add),
                            label: const Text('Tambahkan tile'),
                          ),
                          const Divider(height: AppSpace.xl),
                          Row(children: [
                            const Icon(Icons.notifications_active_outlined),
                            const SizedBox(width: AppSpace.m),
                            Expanded(
                              child: Text('Notifikasi tetap dengan tombol Stop',
                                  style: theme.textTheme.titleSmall),
                            ),
                          ]),
                          const SizedBox(height: AppSpace.s),
                          Text(
                            'Muncul otomatis selama lokasi tiruan aktif dan memuat titik '
                            'yang dipakai.${_sdk >= 33 ? ' Android 13+ butuh izin notifikasi di atas.' : ''}',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  final List<ReadinessItem> items;
  const _Summary({required this.items});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final missing = readinessMissingRequired(items);
    final ready = missing == 0;
    final color = ready ? const Color(0xFF2E7D32) : theme.colorScheme.error;
    final text = ready
        ? 'Siap: semua langkah wajib beres.'
        : '$missing langkah wajib belum beres.';
    return Semantics(
      liveRegion: true,
      child: AppCard(
        child: Row(children: [
          RadarScan(
            size: 60,
            color: color,
            period: const Duration(seconds: 4),
            blips: [
              for (final it in items)
                RadarBlip.seeded(
                  it.title,
                  it.done
                      ? const Color(0xFF2E7D32)
                      : (it.required ? theme.colorScheme.error : theme.colorScheme.outline),
                  pulse: !it.done && it.required,
                ),
            ],
          ),
          const SizedBox(width: AppSpace.m),
          Expanded(child: Text(text, style: theme.textTheme.titleMedium)),
        ]),
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  final ReadinessItem item;
  final VoidCallback onAction;
  const _ItemCard({required this.item, required this.onAction});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = item.done;
    final color = done
        ? const Color(0xFF2E7D32)
        : (item.required ? theme.colorScheme.error : theme.colorScheme.outline);
    return Semantics(
      container: true,
      label: '${item.title}. ${done ? 'Sudah beres' : (item.required ? 'Wajib, belum beres' : 'Opsional, belum diatur')}.',
      child: AppCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(
                done ? Icons.check_circle : (item.required ? Icons.error_outline : Icons.radio_button_unchecked),
                color: color,
              ),
            ),
            const SizedBox(width: AppSpace.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    item.why,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (!done) ...[
                    const SizedBox(height: AppSpace.s),
                    FilledButton.tonal(onPressed: onAction, child: Text(item.actionLabel)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
