import 'dart:async';

import 'package:flutter/material.dart';

import '../services/ip_guard.dart';
import '../services/location_service.dart';

const _hari = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
const _bulan = [
  'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
  'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
];

/// Contoh: "Rabu, 9 Desember 2026 · 07.05.03". [t] sudah digeser ke zona lokasi.
String formatLocalDateTime(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${_hari[t.weekday - 1]}, ${t.day} ${_bulan[t.month - 1]} ${t.year}'
      ' · ${two(t.hour)}.${two(t.minute)}.${two(t.second)}';
}

/// Pratinjau lokasi untuk Setting profil: nama lokasi lengkap (Indonesia),
/// zona waktu, serta tanggal dan jam setempat yang berjalan.
class ProfileLocationPreview extends StatefulWidget {
  final double lat;
  final double lng;
  const ProfileLocationPreview({super.key, required this.lat, required this.lng});

  @override
  State<ProfileLocationPreview> createState() => _ProfileLocationPreviewState();
}

class _ProfileLocationPreviewState extends State<ProfileLocationPreview> {
  final _service = LocationService();
  PlaceInfo? _place;
  TimezoneInfo? _tz;
  bool _busy = false;
  int _token = 0;
  Timer? _debounce;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _load(const Duration(milliseconds: 300));
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _tz?.offsetSeconds != null) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant ProfileLocationPreview old) {
    super.didUpdateWidget(old);
    if ((old.lat - widget.lat).abs() > 1e-5 || (old.lng - widget.lng).abs() > 1e-5) {
      _load(const Duration(milliseconds: 900));
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  // Ditunda agar tidak membanjiri server saat koordinat diketik.
  void _load(Duration delay) {
    _debounce?.cancel();
    final token = ++_token;
    setState(() => _busy = true);
    _debounce = Timer(delay, () async {
      PlaceInfo? place;
      TimezoneInfo? tz;
      try {
        place = await _service.reverse(widget.lat, widget.lng);
      } catch (_) {}
      try {
        tz = await lookupTimezoneInfo(widget.lat, widget.lng, proxy: '');
      } catch (_) {}
      if (!mounted || token != _token) return;
      setState(() {
        _place = place;
        _tz = tz;
        _busy = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tz = _tz;
    final off = tz?.offsetSeconds;
    final local = off == null
        ? null
        : DateTime.now().toUtc().add(Duration(seconds: off));
    final place = _place;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.place_outlined, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  place?.fullName ??
                      (_busy ? 'Mencari nama lokasi…' : 'Nama lokasi tidak ditemukan (butuh internet)'),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.schedule, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  local == null
                      ? (_busy ? 'Mencari zona waktu…' : 'Zona waktu tidak diketahui (butuh internet)')
                      : '${formatLocalDateTime(local)}'
                          '${tz!.abbreviation == null ? '' : ' ${tz.abbreviation}'}'
                          ' · ${tz.id}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
