import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../screens/location_screen.dart';
import '../services/native_bridge.dart';

/// Indikator lokasi tiruan. Hanya tampil saat mock GPS aktif, dengan warna
/// berbeda dari status biasa. Ketuk untuk membuka layar Lokasi; Hentikan
/// mematikan lokasi tiruan setelah konfirmasi.
class MockLocationBadge extends StatefulWidget {
  const MockLocationBadge({super.key});

  @override
  State<MockLocationBadge> createState() => _MockLocationBadgeState();
}

class _MockLocationBadgeState extends State<MockLocationBadge> {
  bool _active = false;
  bool _busy = false;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _poll();
    _ticker = Timer.periodic(const Duration(seconds: 4), (_) => _poll());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    try {
      final m = await NativeBridge.mockLocationStatus();
      final on = m['active'] == true;
      if (mounted && on != _active) setState(() => _active = on);
    } catch (_) {
      // Native tidak menjawab: anggap tidak aktif, tanpa mengganggu layar.
    }
  }

  Future<void> _stop() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Hentikan lokasi tiruan?'),
        content: const Text('Aplikasi lain kembali membaca GPS asli.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Hentikan')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final state = context.read<AppState>();
    try {
      await NativeBridge.stopMockLocation();
    } catch (_) {}
    await state.endMockSession();
    await state.setActiveLocation(null);
    await _poll();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_active) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final loc = context.watch<AppState>().activeLocation;
    final name = loc?.name ?? 'Lokasi custom';
    final acc = loc == null ? '' : ' · ±${loc.accuracy.toStringAsFixed(0)} m';

    return Semantics(
      liveRegion: true,
      label: 'Lokasi tiruan aktif: $name',
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: scheme.tertiaryContainer,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const LocationScreen()),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Row(
                children: [
                  Icon(Icons.my_location, color: scheme.onTertiaryContainer),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'LOKASI TIRUAN AKTIF',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onTertiaryContainer,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                          ),
                        ),
                        Text(
                          '$name$acc',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onTertiaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _stop,
                    child: const Text('Hentikan'),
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
