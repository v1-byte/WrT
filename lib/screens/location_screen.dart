import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/saved_location.dart';
import '../providers/app_state.dart';
import '../services/location_service.dart';
import '../services/native_bridge.dart';

/// Lokasi custom: pilih titik (peta/cari/koordinat/tautan Maps/tersimpan),
/// lalu "Gunakan sebagai lokasi saya" → mock GPS Android + geolocation di WRT Web.
class LocationScreen extends StatefulWidget {
  const LocationScreen({super.key});

  @override
  State<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends State<LocationScreen> {
  static const _mapAspect = 1.4;
  // Lebar peta (derajat bujur) per tingkat zoom.
  static const _spans = <double>[60, 12, 2.4, 0.4, 0.06, 0.01];
  static const _zoomLabels = <String>[
    'Negara', 'Pulau', 'Kota', 'Kecamatan', 'Jalan', 'Presisi'
  ];

  final _service = LocationService();

  double _lat = -6.2088;
  double _lng = 106.8456;
  double _viewLat = -6.2088;
  double _viewLng = 106.8456;
  int _zoom = 1;
  double _accuracy = 10;

  bool _mockActive = false;
  bool _overlayActive = false;
  bool _canOverlay = false;
  bool _busy = false;
  bool _searching = false;
  String _status = 'Pilih titik lokasi, lalu tekan "Gunakan sebagai lokasi saya"';
  String _pickedName = '';
  List<GeoResult> _results = [];

  final _latCtrl = TextEditingController();
  final _lngCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();

  double get _span => _spans[_zoom];
  double get _latSpan => _span / _mapAspect;

  @override
  void initState() {
    super.initState();
    final active = context.read<AppState>().activeLocation;
    if (active != null) {
      _lat = active.lat;
      _lng = active.lng;
      _viewLat = active.lat;
      _viewLng = active.lng;
      _accuracy = active.accuracy.clamp(1, 100).toDouble();
      _pickedName = active.name;
      _nameCtrl.text = active.name;
    }
    _syncFields();
    _refreshStatus();
  }

  @override
  void dispose() {
    _latCtrl.dispose();
    _lngCtrl.dispose();
    _nameCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _syncFields() {
    _latCtrl.text = _lat.toStringAsFixed(6);
    _lngCtrl.text = _lng.toStringAsFixed(6);
  }

  /// Pasang titik baru; [center] = geser tampilan peta ke titik itu.
  void _setPoint(double lat, double lng, {String? name, bool center = true, String? status}) {
    setState(() {
      _lat = lat;
      _lng = lng;
      if (center) {
        _viewLat = lat;
        _viewLng = lng;
      }
      if (name != null) {
        _pickedName = name;
        _nameCtrl.text = name;
      }
      _syncFields();
      _status = status ??
          'Titik: ${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)} — tekan "Gunakan sebagai lokasi saya"';
    });
  }

  Future<void> _refreshStatus() async {
    try {
      final mock = await NativeBridge.mockLocationStatus();
      final can = await NativeBridge.canDrawOverlays();
      final ov = await NativeBridge.overlayActive();
      if (!mounted) return;
      setState(() {
        _mockActive = mock['active'] == true;
        _canOverlay = can;
        _overlayActive = ov;
      });
    } catch (e) {
      if (mounted) setState(() => _status = 'Status: $e');
    }
  }

  // ---------- Peta ----------
  void _onMapTap(Offset local, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final nx = (local.dx / size.width).clamp(0.0, 1.0);
    final ny = (local.dy / size.height).clamp(0.0, 1.0);
    final lat = (_viewLat + _latSpan / 2 - ny * _latSpan).clamp(-90.0, 90.0);
    final lng = (_viewLng - _span / 2 + nx * _span).clamp(-180.0, 180.0);
    _setPoint(lat, lng, center: false);
  }

  Offset? _cursorPixel(Size size) {
    final nx = (_lng - (_viewLng - _span / 2)) / _span;
    final ny = ((_viewLat + _latSpan / 2) - _lat) / _latSpan;
    if (nx < 0 || nx > 1 || ny < 0 || ny > 1) return null; // di luar tampilan
    return Offset(nx * size.width, ny * size.height);
  }

  String _scaleLabel() {
    final km = _span * 111.32 * math.cos(_viewLat * math.pi / 180);
    if (km >= 10) return '≈ ${km.toStringAsFixed(0)} km';
    if (km >= 1) return '≈ ${km.toStringAsFixed(1)} km';
    return '≈ ${(km * 1000).toStringAsFixed(0)} m';
  }

  // ---------- Input titik ----------
  void _applyFromFields() {
    final la = double.tryParse(_latCtrl.text.trim().replaceAll(',', '.'));
    final ln = double.tryParse(_lngCtrl.text.trim().replaceAll(',', '.'));
    if (la == null || ln == null) {
      setState(() => _status = 'Lat/Lng tidak valid');
      return;
    }
    if (!LocationService.validCoord(la, ln)) {
      setState(() => _status = 'Rentang lat -90..90, lng -180..180');
      return;
    }
    _setPoint(la, ln);
  }

  Future<void> _pasteCoords() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final parsed = LocationService.parseCoordinates(data?.text ?? '');
    if (parsed == null) {
      if (mounted) {
        setState(() => _status =
            'Clipboard bukan koordinat. Contoh: -6.2088, 106.8456 atau tautan Google Maps.');
      }
      return;
    }
    _setPoint(parsed.$1, parsed.$2, status: 'Koordinat ditempel dari clipboard');
  }

  Future<void> _search() async {
    final q = _searchCtrl.text.trim();
    // Koordinat / tautan Maps langsung dipakai tanpa jaringan.
    final direct = LocationService.parseCoordinates(q);
    if (direct != null) {
      _setPoint(direct.$1, direct.$2, status: 'Koordinat dari input pencarian');
      setState(() => _results = []);
      return;
    }
    if (q.length < 3) {
      setState(() => _status = 'Ketik minimal 3 huruf nama tempat');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _results = [];
    });
    try {
      final r = await _service.search(q);
      if (!mounted) return;
      setState(() {
        _results = r;
        _status = r.isEmpty
            ? 'Tempat tidak ditemukan. Coba kata kunci lain atau isi koordinat.'
            : 'Pilih salah satu hasil';
      });
    } catch (e) {
      if (mounted) setState(() => _status = 'Pencarian gagal (cek internet): $e');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  String _shortName(String full) {
    final parts = full.split(',');
    return parts.take(2).map((e) => e.trim()).join(', ');
  }

  // ---------- Simpan ----------
  Future<void> _saveCurrent() async {
    final state = context.read<AppState>();
    final name = _nameCtrl.text.trim().isEmpty
        ? 'Lokasi ${state.savedLocations.length + 1}'
        : _nameCtrl.text.trim();
    await state.addSavedLocation(name, _lat, _lng);
    if (!mounted) return;
    setState(() {
      _pickedName = name;
      _status = 'Disimpan: $name';
    });
  }

  // ---------- Aktifkan / Stop ----------
  Future<void> _activate() async {
    final state = context.read<AppState>();
    _applyFromFields();
    if (!LocationService.validCoord(_lat, _lng)) return;
    setState(() => _busy = true);
    final name = _nameCtrl.text.trim().isNotEmpty
        ? _nameCtrl.text.trim()
        : (_pickedName.isNotEmpty
            ? _pickedName
            : '${_lat.toStringAsFixed(4)}, ${_lng.toStringAsFixed(4)}');
    // 1) Web: langsung berlaku (tidak butuh izin sistem).
    await state.setActiveLocation(
      ActiveLocation(name: name, lat: _lat, lng: _lng, accuracy: _accuracy),
    );
    // 2) GPS sistem lewat mock provider Android.
    String msg;
    try {
      await NativeBridge.startMockLocation(_lat, _lng, accuracy: _accuracy);
      await Future.delayed(const Duration(milliseconds: 500));
      await _refreshStatus();
      msg = _mockActive
          ? 'Lokasi berada: $name — aktif di GPS sistem & WRT Web'
          : 'WRT Web memakai "$name". GPS sistem belum aktif: Opsi pengembang → '
              'Pilih aplikasi lokasi tiruan → WRT, lalu tekan lagi.';
    } on PlatformException catch (e) {
      msg = 'WRT Web memakai "$name". GPS sistem gagal: ${e.message ?? e.code}';
    } catch (e) {
      msg = 'WRT Web memakai "$name". GPS sistem gagal: $e';
    }
    if (!mounted) return;
    setState(() {
      _status = msg;
      _busy = false;
    });
  }

  Future<void> _stop() async {
    final state = context.read<AppState>();
    setState(() => _busy = true);
    try {
      await NativeBridge.stopMockLocation();
    } catch (_) {}
    await state.setActiveLocation(null);
    await Future.delayed(const Duration(milliseconds: 300));
    await _refreshStatus();
    if (mounted) {
      setState(() {
        _busy = false;
        _status = 'Lokasi custom dimatikan — kembali ke lokasi asli';
      });
    }
  }

  Future<void> _toggleOverlay() async {
    setState(() => _busy = true);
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
                content: Text('Izinkan tampil di atas aplikasi lain, lalu tekan Overlay lagi'),
              ),
            );
          }
          await _refreshStatus();
          return;
        }
        await NativeBridge.startOverlay();
      }
      await Future.delayed(const Duration(milliseconds: 300));
      await _refreshStatus();
    } on PlatformException catch (e) {
      if (mounted) setState(() => _status = e.message ?? e.code);
    } catch (e) {
      if (mounted) setState(() => _status = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<AppState>();
    final active = state.activeLocation;
    final isOn = active != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Lokasi custom'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refreshStatus,
            tooltip: 'Muat status',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ===== Status lokasi berada =====
          Card(
            color: isOn
                ? theme.colorScheme.primaryContainer
                : theme.colorScheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(isOn ? Icons.gps_fixed : Icons.gps_not_fixed,
                          color: isOn ? theme.colorScheme.primary : null),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isOn ? 'Lokasi berada: ${active.name}' : 'Memakai lokasi asli',
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                    ],
                  ),
                  if (isOn) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${active.lat.toStringAsFixed(5)}, ${active.lng.toStringAsFixed(5)} · '
                      'akurasi ±${active.accuracy.toStringAsFixed(0)} m · '
                      'GPS sistem: ${_mockActive ? "aktif" : "belum aktif"} · WRT Web: aktif',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(_status, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // ===== Cari tempat =====
          TextField(
            controller: _searchCtrl,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              labelText: 'Cari tempat / alamat / tautan Maps',
              hintText: 'mis. Monas Jakarta',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      icon: const Icon(Icons.arrow_forward),
                      onPressed: _search,
                      tooltip: 'Cari',
                    ),
              isDense: true,
            ),
          ),
          for (final r in _results)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.place_outlined),
              title: Text(_shortName(r.name), maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(r.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () {
                _setPoint(r.lat, r.lng, name: _shortName(r.name));
                setState(() => _results = []);
              },
            ),
          const SizedBox(height: 12),

          // ===== Peta =====
          Row(
            children: [
              Text('Peta pilih titik', style: theme.textTheme.titleSmall),
              const Spacer(),
              TextButton.icon(
                onPressed: () => setState(() {
                  _viewLat = _lat;
                  _viewLng = _lng;
                }),
                icon: const Icon(Icons.center_focus_strong, size: 18),
                label: const Text('Pusatkan'),
              ),
            ],
          ),
          AspectRatio(
            aspectRatio: _mapAspect,
            child: LayoutBuilder(
              builder: (context, c) {
                final size = Size(c.maxWidth, c.maxHeight);
                return GestureDetector(
                  onTapDown: (d) => _onMapTap(d.localPosition, size),
                  onPanUpdate: (d) => _onMapTap(d.localPosition, size),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: theme.colorScheme.outlineVariant),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
                          theme.colorScheme.surfaceContainerHighest,
                          theme.colorScheme.tertiaryContainer.withValues(alpha: 0.25),
                        ],
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: CustomPaint(
                        painter: _MapGridPainter(
                          cursor: _cursorPixel(size),
                          active: isOn,
                          theme: theme,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Row(
            children: [
              const Icon(Icons.zoom_in, size: 18),
              Expanded(
                child: Slider(
                  value: _zoom.toDouble(),
                  min: 0,
                  max: (_spans.length - 1).toDouble(),
                  divisions: _spans.length - 1,
                  label: _zoomLabels[_zoom],
                  onChanged: (v) => setState(() => _zoom = v.round()),
                ),
              ),
              SizedBox(
                width: 92,
                child: Text(
                  '${_zoomLabels[_zoom]}\n${_scaleLabel()}',
                  textAlign: TextAlign.end,
                  style: theme.textTheme.labelSmall,
                ),
              ),
            ],
          ),
          Text(
            'Peta grid (tanpa gambar peta). Ketuk/geser untuk menaruh titik; naikkan zoom '
            'untuk presisi, atau isi koordinat persis di bawah.',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),

          // ===== Koordinat =====
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _latCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: const InputDecoration(labelText: 'Latitude', isDense: true),
                  onSubmitted: (_) => _applyFromFields(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _lngCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: const InputDecoration(labelText: 'Longitude', isDense: true),
                  onSubmitted: (_) => _applyFromFields(),
                ),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: _pasteCoords,
                icon: const Icon(Icons.content_paste, size: 18),
                label: const Text('Tempel'),
              ),
              TextButton(
                onPressed: _applyFromFields,
                child: const Text('Terapkan'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('Akurasi: ±${_accuracy.toStringAsFixed(0)} m', style: theme.textTheme.bodySmall),
          Slider(
            value: _accuracy,
            min: 1,
            max: 100,
            divisions: 99,
            label: '±${_accuracy.toStringAsFixed(0)} m',
            onChanged: (v) => setState(() => _accuracy = v),
          ),
          const SizedBox(height: 4),

          // ===== Nama + simpan =====
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama lokasi (opsional)',
                    prefixIcon: Icon(Icons.label_outline),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: _saveCurrent,
                icon: const Icon(Icons.bookmark_add_outlined),
                tooltip: 'Simpan lokasi ini',
              ),
            ],
          ),
          const SizedBox(height: 16),

          // ===== Tombol utama =====
          Row(
            children: [
              Expanded(
                flex: 3,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _activate,
                  icon: const Icon(Icons.my_location),
                  label: const Text('Gunakan sebagai lokasi saya'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 1,
                child: OutlinedButton(
                  onPressed: _busy || !isOn ? null : _stop,
                  child: const Text('Stop'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // ===== Tersimpan =====
          Text('Lokasi tersimpan', style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          if (state.savedLocations.isEmpty)
            Text(
              'Belum ada. Pilih titik, beri nama, lalu ketuk ikon bookmark.',
              style: theme.textTheme.bodySmall,
            ),
          for (final s in state.savedLocations)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.bookmark_outline),
              title: Text(s.name),
              subtitle: Text(s.coordLabel),
              onTap: () => _setPoint(s.lat, s.lng, name: s.name),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Hapus',
                onPressed: () => state.removeSavedLocation(s.id),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in _presets)
                ActionChip(
                  label: Text(p.$1),
                  onPressed: () => _setPoint(p.$2, p.$3, name: p.$1),
                ),
            ],
          ),
          const SizedBox(height: 20),

          // ===== Overlay =====
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.layers_outlined),
                      const SizedBox(width: 8),
                      Text('Overlay mengambang', style: theme.textTheme.titleSmall),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _overlayActive
                        ? 'Ikon perisai aktif di atas aplikasi lain. Tekan lama pada ikon untuk menutup.'
                        : _canOverlay
                            ? 'Siap dijalankan.'
                            : 'Butuh izin "Tampil di atas aplikasi lain".',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _busy ? null : _toggleOverlay,
                      icon: Icon(_overlayActive ? Icons.visibility_off : Icons.visibility),
                      label: Text(_overlayActive ? 'Matikan overlay' : 'Aktifkan overlay'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Pengaturan sistem', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.developer_mode),
            title: const Text('Opsi pengembang'),
            subtitle: const Text('Pilih aplikasi lokasi tiruan = WRT'),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => NativeBridge.openDeveloperSettings(),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.settings_applications),
            title: const Text('Info aplikasi WRT'),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => NativeBridge.openAppSettings(),
          ),
          const SizedBox(height: 8),
          Text(
            'Di WRT Web, halaman menerima lokasi ini langsung. Untuk aplikasi lain, Android '
            'memakai test provider (ditandai mock; sebagian app dapat mendeteksi atau '
            'mengabaikannya). Bukan perubahan GPS fisik. Pencarian tempat memakai '
            'OpenStreetMap Nominatim lewat internet.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  static const _presets = <(String, double, double)>[
    ('Jakarta', -6.2088, 106.8456),
    ('Surabaya', -7.2575, 112.7521),
    ('Bandung', -6.9175, 107.6191),
    ('Medan', 3.5952, 98.6722),
    ('Makassar', -5.1477, 119.4327),
    ('Denpasar', -8.6705, 115.2126),
  ];
}

class _MapGridPainter extends CustomPainter {
  final Offset? cursor;
  final bool active;
  final ThemeData theme;

  _MapGridPainter({
    required this.cursor,
    required this.active,
    required this.theme,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = theme.colorScheme.outline.withValues(alpha: 0.25)
      ..strokeWidth = 1;
    const cols = 7;
    const rows = 5;
    for (var i = 1; i < cols; i++) {
      final x = size.width * i / cols;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var j = 1; j < rows; j++) {
      final y = size.height * j / rows;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final c = cursor;
    if (c == null) {
      final tp = TextPainter(
        text: TextSpan(
          text: 'Titik di luar tampilan — ketuk "Pusatkan"',
          style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width - 16);
      tp.paint(canvas, const Offset(8, 8));
      return;
    }

    final color = active ? theme.colorScheme.primary : theme.colorScheme.error;
    final cross = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    canvas.drawLine(Offset(c.dx - 18, c.dy), Offset(c.dx + 18, c.dy), cross);
    canvas.drawLine(Offset(c.dx, c.dy - 18), Offset(c.dx, c.dy + 18), cross);
    canvas.drawCircle(c, 8, Paint()..color = color.withValues(alpha: 0.9));
    canvas.drawCircle(
      c,
      8,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
    if (active) {
      canvas.drawCircle(
        c,
        16,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = theme.colorScheme.primary.withValues(alpha: 0.45),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MapGridPainter old) =>
      old.cursor != cursor || old.active != active;
}
