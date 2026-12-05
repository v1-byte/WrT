import 'dart:async';

import 'package:flutter/material.dart';
import '../services/geo_format.dart';
import '../services/ip_guard.dart';
import '../services/location_service.dart';
import '../services/native_bridge.dart';
import '../services/network_diagnostics.dart'
    show IpResult, parseCloudflareTrace;
import '../services/webview_ip_probe.dart';

/// Kartu "Kesiapan & kecocokan" untuk layar Lokasi: status WRT Web dan GPS
/// sistem, zona waktu + jam setempat titik target (berjalan langsung), dan
/// cek kecocokan IP keluar dengan lokasi.
class LocationInsightCard extends StatefulWidget {
  final double lat;
  final double lng;
  final bool webActive;
  final bool mockActive;

  /// WRT dipilih di Opsi pengembang sebagai aplikasi lokasi tiruan
  /// (null = tidak diketahui).
  final bool? appSelected;

  /// Proxy profil aktif (kosong = tanpa proxy). Dipakai agar pengukuran IP dan
  /// zona waktu lewat jalur jaringan yang sama dengan WRT Web.
  final String proxy;
  final VoidCallback onOpenDeveloperSettings;

  const LocationInsightCard({
    super.key,
    required this.lat,
    required this.lng,
    required this.webActive,
    required this.mockActive,
    required this.appSelected,
    required this.proxy,
    required this.onOpenDeveloperSettings,
  });

  @override
  State<LocationInsightCard> createState() => _LocationInsightCardState();
}

class _LocationInsightCardState extends State<LocationInsightCard> {
  TimezoneInfo? _tz;
  bool _tzBusy = false;
  int _tzToken = 0;
  Timer? _debounce;
  Timer? _clock;

  IpResult? _ip;
  bool _ipBusy = false;

  @override
  void initState() {
    super.initState();
    _scheduleTz(const Duration(milliseconds: 300));
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _tz?.offsetSeconds != null) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant LocationInsightCard old) {
    super.didUpdateWidget(old);
    if ((old.lat - widget.lat).abs() > 1e-5 ||
        (old.lng - widget.lng).abs() > 1e-5) {
      _scheduleTz(const Duration(milliseconds: 900));
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  void _scheduleTz(Duration delay) {
    _debounce?.cancel();
    final token = ++_tzToken;
    setState(() => _tzBusy = true);
    _debounce = Timer(delay, () async {
      final proxy = widget.proxy.trim();
      TimezoneInfo? info;
      try {
        info = await lookupTimezoneInfo(widget.lat, widget.lng, proxy: proxy);
      } finally {
        // Pengukuran memasang proxy ke seluruh WebView; lepas lagi.
        if (proxy.isNotEmpty) {
          try {
            await NativeBridge.clearWebProxy();
          } catch (_) {}
        }
      }
      if (!mounted || token != _tzToken) return;
      setState(() {
        _tz = info;
        _tzBusy = false;
      });
    });
  }

  Future<void> _checkIp() async {
    setState(() => _ipBusy = true);
    final proxy = widget.proxy.trim();
    IpResult r;
    try {
      r = parseCloudflareTrace(await fetchTraceViaWebView(proxy));
    } on WebViewProbeException catch (e) {
      r = IpResult(error: e.message);
    } catch (e) {
      r = IpResult(error: '$e');
    } finally {
      if (proxy.isNotEmpty) {
        try {
          await NativeBridge.clearWebProxy();
        } catch (_) {}
      }
    }
    if (!mounted) return;
    setState(() {
      _ip = r;
      _ipBusy = false;
    });
  }

  Widget _row(
    ThemeData theme, {
    required IconData icon,
    required Color? color,
    required String title,
    required Widget body,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.labelLarge),
                const SizedBox(height: 2),
                body,
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ok = theme.colorScheme.primary;
    final bad = theme.colorScheme.error;
    final small = theme.textTheme.bodySmall;

    // --- GPS sistem ---
    IconData gpsIcon;
    Color? gpsColor;
    Widget gpsBody;
    if (widget.mockActive) {
      gpsIcon = Icons.check_circle;
      gpsColor = ok;
      gpsBody = Text('Mock GPS berjalan: aplikasi lain membaca titik ini.',
          style: small);
    } else if (!widget.webActive) {
      gpsIcon = Icons.radio_button_unchecked;
      gpsColor = null;
      gpsBody = Text('Tidak aktif (memakai GPS asli).', style: small);
    } else if (widget.appSelected == false) {
      gpsIcon = Icons.error_outline;
      gpsColor = bad;
      gpsBody = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'WRT belum dipilih sebagai aplikasi lokasi tiruan, jadi hanya WRT '
            'Web yang memakai lokasi ini.',
            style: small?.copyWith(color: bad),
          ),
          TextButton.icon(
            onPressed: widget.onOpenDeveloperSettings,
            icon: const Icon(Icons.developer_mode, size: 18),
            label: const Text('Buka opsi pengembang'),
          ),
        ],
      );
    } else {
      gpsIcon = Icons.info_outline;
      gpsColor = null;
      gpsBody = Text(
          widget.appSelected == true
              ? 'WRT sudah dipilih sebagai aplikasi lokasi tiruan. Tekan '
                  '"Gunakan lokasi ini" lagi untuk menyalakan.'
              : 'GPS sistem belum menyala.',
          style: small);
    }

    // --- Zona waktu ---
    Widget tzBody;
    final tz = _tz;
    if (tz == null) {
      tzBody = Text(
        _tzBusy ? 'Mencari zona waktu…' : 'Tidak diketahui (butuh internet).',
        style: small,
      );
    } else {
      final off = tz.offsetSeconds;
      final label = [
        tz.id,
        if (tz.abbreviation != null) tz.abbreviation!,
        if (off != null) formatUtcOffset(off),
      ].join(' · ');
      if (off == null) {
        tzBody = Text(label, style: small);
      } else {
        final wall = localTimeAt(off, DateTime.now().toUtc());
        tzBody = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              formatClock(wall),
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            Text('${formatDateId(wall)}\n$label', style: small),
          ],
        );
      }
    }

    // --- IP vs lokasi ---
    Widget ipBody;
    IconData ipIcon = Icons.public;
    Color? ipColor;
    final ip = _ip;
    if (_ipBusy) {
      ipBody = Text('Mengukur IP keluar…', style: small);
    } else if (ip == null) {
      ipBody = Text(
        widget.proxy.trim().isEmpty
            ? 'Belum diperiksa (tanpa proxy: IP jaringan aktif).'
            : 'Belum diperiksa (lewat proxy profil aktif).',
        style: small,
      );
    } else if (!ip.ok) {
      ipIcon = Icons.error_outline;
      ipColor = bad;
      ipBody = Text('Gagal mengukur IP${ip.error == null ? '' : ': ${ip.error}'}',
          style: small?.copyWith(color: bad));
    } else {
      final warn = locationVsExitWarning(widget.lat, widget.lng, ip.country);
      final inId = LocationService.inIndonesiaBox(widget.lat, widget.lng);
      final verifiable = inId;
      ipIcon = warn != null
          ? Icons.warning_amber_rounded
          : (verifiable ? Icons.check_circle : Icons.public);
      ipColor = warn != null ? bad : (verifiable ? ok : null);
      ipBody = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
              '${ip.ip}${ip.country == null ? '' : ' (${ip.country})'}',
              style: theme.textTheme.bodyMedium),
          Text(
            warn ??
                (verifiable
                    ? 'Negara IP cocok dengan lokasi.'
                    : 'Kecocokan negara hanya bisa dipastikan untuk lokasi di Indonesia.'),
            style: small?.copyWith(color: warn != null ? bad : null),
          ),
        ],
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Kesiapan & kecocokan', style: theme.textTheme.titleSmall),
            _row(
              theme,
              icon: widget.webActive
                  ? Icons.check_circle
                  : Icons.radio_button_unchecked,
              color: widget.webActive ? ok : null,
              title: 'WRT Web',
              body: Text(
                widget.webActive
                    ? 'Halaman menerima lokasi ini (geolokasi + zona waktu).'
                    : 'Tidak aktif (memakai lokasi asli).',
                style: small,
              ),
            ),
            _row(theme,
                icon: gpsIcon, color: gpsColor, title: 'GPS sistem', body: gpsBody),
            _row(theme,
                icon: Icons.schedule,
                color: null,
                title: 'Jam setempat titik ini',
                body: tzBody),
            _row(
              theme,
              icon: ipIcon,
              color: ipColor,
              title: 'IP keluar vs lokasi',
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ipBody,
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _ipBusy ? null : _checkIp,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: Text(ip == null ? 'Periksa IP' : 'Periksa ulang'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
