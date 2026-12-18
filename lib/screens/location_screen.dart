import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import '../models/saved_location.dart';
import '../providers/app_state.dart';
import '../services/geo_format.dart';
import '../services/location_service.dart';
import '../services/map_tiles.dart';
import '../services/native_bridge.dart';
import '../widgets/location_insight_card.dart';
import '../widgets/spring_switch.dart';

/// Lokasi custom: pilih titik (peta/cari/koordinat/tautan Maps/tersimpan),
/// lalu "Gunakan sebagai lokasi saya" → mock GPS Android + geolocation di WRT Web.
class LocationScreen extends StatefulWidget {
  const LocationScreen({super.key});

  @override
  State<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends State<LocationScreen> {
  static const _tileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static final _indonesiaBounds = LatLngBounds(
    const LatLng(LocationService.idSouth, LocationService.idWest),
    const LatLng(LocationService.idNorth, LocationService.idEast),
  );

  late final LocationService _service;
  MapTileKit? _tiles;
  final _mapController = MapController();
  bool _mapReady = false;
  bool _mapTouching = false; // true saat jari di peta: ListView tidak ikut scroll
  bool _hasActiveAtStart = false;
  bool _userPicked = false; // sembunyikan petunjuk setelah pengguna memilih titik

  double _lat = -6.2088;
  double _lng = 106.8456;
  double _accuracy = 10;

  // Lokasi asli dari GPS perangkat (hanya dipakai bila lokasi tiruan belum aktif).
  LatLng? _realPos;
  bool _locating = false;

  bool _indonesiaOnly = true;
  PlaceInfo? _place;
  bool _placeBusy = false;
  int _geoToken = 0;
  String _autoName = '';

  bool _mockActive = false;
  bool? _appSelected; // WRT dipilih sebagai aplikasi lokasi tiruan
  Timer? _poll;
  bool _overlayActive = false;
  bool _canOverlay = false;
  bool _busy = false;
  bool _searching = false;
  String _status = 'Cari tempat atau ketuk peta, lalu tekan "Gunakan lokasi ini"';
  String _pickedName = '';
  List<GeoResult> _results = [];

  final _latCtrl = TextEditingController();
  final _lngCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    _service = LocationService(fetcher: app.routedFetcher);
    _initTiles(app);
    final active = app.activeLocation;
    if (active != null) {
      _hasActiveAtStart = true;
      _lat = active.lat;
      _lng = active.lng;
      _accuracy = active.accuracy.clamp(1, 100).toDouble();
      _pickedName = active.name;
      _nameCtrl.text = active.name;
    }
    _syncFields();
    _refreshStatus();
    // Status GPS sistem diperbarui berkala selagi layar terbuka, jadi langsung
    // terlihat saat pengguna kembali dari Opsi pengembang.
    _poll = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _refreshStatus(quiet: true),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _lookupPlace());
  }

  /// Tile lewat rute proxy (bukan koneksi langsung aplikasi) + cache offline.
  /// Sebelum siap, lapisan tile tidak dibuat supaya tidak ada permintaan langsung.
  Future<void> _initTiles(AppState app) async {
    try {
      final kit = await MapTileKit.create(
        resolve: app.resolveSmallRoute,
        cacheEnabled: app.tileCacheEnabled,
      );
      if (!mounted) {
        kit.dispose();
        return;
      }
      setState(() => _tiles = kit);
    } catch (_) {}
  }

  @override
  void dispose() {
    _tiles?.dispose();
    _poll?.cancel();
    _mapController.dispose();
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

  /// Pasang titik target baru; [center] = geser kamera peta ke titik itu.
  void _setPoint(double lat, double lng, {String? name, bool center = true, String? status}) {
    setState(() {
      _lat = lat;
      _lng = lng;
      _userPicked = true;
      if (name != null) {
        _pickedName = name;
        _nameCtrl.text = name;
        _autoName = '';
      }
      _syncFields();
      _status = status ??
          'Lokasi dipilih — tekan "Gunakan lokasi ini"';
    });
    if (center) _moveMap(lat, lng, minZoom: 11);
    _lookupPlace();
  }

  /// Geser kamera peta ke titik; [minZoom] = dekatkan bila peta masih jauh.
  void _moveMap(double lat, double lng, {double minZoom = 0}) {
    if (!_mapReady) return;
    final z = _mapController.camera.zoom;
    _mapController.move(LatLng(lat, lng), z < minZoom ? minZoom : z);
  }

  /// Tombol "Lokasi saya": bila lokasi tiruan aktif (sudah "Gunakan"), pakai itu;
  /// bila belum, ambil posisi GPS perangkat.
  Future<void> _goMyLocation() async {
    final active = context.read<AppState>().activeLocation;
    if (active != null) {
      _moveMap(active.lat, active.lng, minZoom: 12);
      setState(() => _status = 'Lokasi saat ini: ${active.name} (diterapkan lewat Gunakan)');
      return;
    }
    setState(() {
      _locating = true;
      _status = 'Mengambil lokasi GPS…';
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw 'GPS perangkat mati — nyalakan Lokasi di pengaturan';
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        throw 'Izin lokasi ditolak — izinkan di Info aplikasi WRT';
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!mounted) return;
      setState(() {
        _realPos = LatLng(pos.latitude, pos.longitude);
        _status = 'Lokasi saat ini (GPS): '
            '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}';
      });
      _moveMap(pos.latitude, pos.longitude, minZoom: 14);
    } catch (e) {
      if (mounted) setState(() => _status = 'Lokasi saya gagal: $e');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// Cari nama tempat untuk target (ditunda sebentar agar tidak membanjiri server).
  Future<void> _lookupPlace() async {
    final token = ++_geoToken;
    final lat = _lat, lng = _lng;
    if (mounted) setState(() => _placeBusy = true);
    await Future.delayed(const Duration(milliseconds: 700));
    if (!mounted || token != _geoToken) return;
    final info = await _service.reverse(lat, lng);
    if (!mounted || token != _geoToken) return;
    setState(() {
      _place = info;
      _placeBusy = false;
      final typed = _nameCtrl.text.trim();
      if (info != null &&
          info.shortName.isNotEmpty &&
          (typed.isEmpty || typed == _autoName)) {
        _autoName = info.shortName;
        _nameCtrl.text = info.shortName;
        _pickedName = info.shortName;
      }
    });
  }

  Future<void> _refreshStatus({bool quiet = false}) async {
    try {
      final mock = await NativeBridge.mockLocationStatus();
      final can = await NativeBridge.canDrawOverlays();
      final ov = await NativeBridge.overlayActive();
      if (!mounted) return;
      setState(() {
        _mockActive = mock['active'] == true;
        final sel = mock['appSelected'];
        _appSelected = sel is bool ? sel : null;
        _canOverlay = can;
        _overlayActive = ov;
      });
    } catch (e) {
      if (mounted && !quiet) setState(() => _status = 'Status: $e');
    }
  }

  // ---------- Peta ----------
  void _onMapTap(LatLng p) {
    _setPoint(p.latitude, p.longitude, center: false);
  }

  String _distanceKm(double lat, double lng) {
    final km = const Distance().as(
      LengthUnit.Kilometer,
      LatLng(lat, lng),
      LatLng(_lat, _lng),
    );
    if (km >= 100) return '${km.toStringAsFixed(0)} km';
    if (km >= 1) return '${km.toStringAsFixed(1)} km';
    return '${(km * 1000).toStringAsFixed(0)} m';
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
      final r = await _service.search(q, indonesiaOnly: _indonesiaOnly);
      if (!mounted) return;
      setState(() {
        _results = r;
        _status = r.isEmpty
            ? 'Tempat tidak ditemukan${_indonesiaOnly ? " di Indonesia" : ""}. Coba kata kunci lain atau isi koordinat.'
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
      await state.startMockSession(
        ActiveLocation(name: name, lat: _lat, lng: _lng, accuracy: _accuracy),
      );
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
      _realPos = null; // lokasi saat ini = lokasi yang baru diterapkan
      _status = msg;
      _busy = false;
    });
    _moveMap(_lat, _lng, minZoom: 12);
  }

  Future<void> _stop() async {
    final state = context.read<AppState>();
    setState(() => _busy = true);
    try {
      await NativeBridge.stopMockLocation();
    } catch (_) {}
    await state.endMockSession();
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
    final LatLng? cur = isOn ? LatLng(active.lat, active.lng) : _realPos;
    final targetName = (_place?.shortName.isNotEmpty ?? false)
        ? _place!.shortName
        : (_pickedName.isNotEmpty ? _pickedName : 'Titik terpilih');

    return Scaffold(
      appBar: AppBar(title: const Text('Lokasi tiruan')),
      body: ListView(
        physics: _mapTouching ? const NeverScrollableScrollPhysics() : null,
        padding: const EdgeInsets.all(16),
        children: [
          // ===== Status =====
          Card(
            color: isOn
                ? theme.colorScheme.primaryContainer
                : theme.colorScheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(isOn ? Icons.gps_fixed : Icons.gps_not_fixed,
                      color: isOn ? theme.colorScheme.primary : null),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isOn ? 'Lokasi saat ini: ${active.name}' : 'Memakai lokasi asli',
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(_status, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // ===== Cari =====
          TextField(
            controller: _searchCtrl,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: 'Cari tempat, mis. Monas Jakarta',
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
          Listener(
            onPointerDown: (_) => setState(() => _mapTouching = true),
            onPointerUp: (_) => setState(() => _mapTouching = false),
            onPointerCancel: (_) => setState(() => _mapTouching = false),
            child: SizedBox(
              height: 340,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Stack(
                  children: [
                    FlutterMap(
                      mapController: _mapController,
                      options: MapOptions(
                        initialCenter: LatLng(_lat, _lng),
                        initialZoom: 11,
                        initialCameraFit: _hasActiveAtStart
                            ? null
                            : CameraFit.bounds(
                                bounds: _indonesiaBounds,
                                padding: const EdgeInsets.all(8),
                              ),
                        minZoom: 3,
                        maxZoom: 18,
                        onMapReady: () => _mapReady = true,
                        onTap: (tapPos, point) => _onMapTap(point),
                      ),
                      children: [
                        if (_tiles != null)
                          TileLayer(
                            urlTemplate: _tileUrl,
                            userAgentPackageName: 'com.frostbyte.wrt',
                            tileProvider: _tiles!.provider,
                          ),
                        if (cur != null)
                          PolylineLayer(polylines: [
                            Polyline(
                              points: [cur, LatLng(_lat, _lng)],
                              strokeWidth: 2.5,
                              color: theme.colorScheme.primary.withValues(alpha: 0.7),
                            ),
                          ]),
                        CircleLayer(circles: [
                          CircleMarker(
                            point: LatLng(_lat, _lng),
                            radius: _accuracy,
                            useRadiusInMeter: true,
                            color: theme.colorScheme.error.withValues(alpha: 0.15),
                            borderColor: theme.colorScheme.error.withValues(alpha: 0.6),
                            borderStrokeWidth: 1.5,
                          ),
                        ]),
                        MarkerLayer(markers: [
                          if (cur != null)
                            Marker(
                              point: cur,
                              width: 30,
                              height: 30,
                              child: Icon(Icons.my_location,
                                  size: 28, color: theme.colorScheme.primary),
                            ),
                          Marker(
                            point: LatLng(_lat, _lng),
                            width: 44,
                            height: 44,
                            alignment: Alignment.topCenter,
                            child: Icon(Icons.location_on,
                                size: 44, color: theme.colorScheme.error),
                          ),
                        ]),
                        RichAttributionWidget(
                          alignment: AttributionAlignment.bottomLeft,
                          showFlutterMapAttribution: false,
                          attributions: [
                            TextSourceAttribution('© OpenStreetMap contributors'),
                          ],
                        ),
                      ],
                    ),
                    if (!_userPicked)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 10,
                        child: Center(
                          child: Material(
                            elevation: 2,
                            borderRadius: BorderRadius.circular(20),
                            color: theme.colorScheme.surface.withValues(alpha: 0.95),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              child: Text('Ketuk peta untuk memilih lokasi'),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: FloatingActionButton.small(
                        heroTag: null,
                        tooltip: 'Pindah ke lokasi saya sekarang',
                        onPressed: _locating ? null : _goMyLocation,
                        child: _locating
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.my_location),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // ===== Lokasi dipilih + tombol utama =====
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.location_on, color: theme.colorScheme.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          targetName,
                          style: theme.textTheme.titleMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.bookmark_add_outlined),
                        tooltip: 'Simpan lokasi ini',
                        onPressed: _saveCurrent,
                      ),
                    ],
                  ),
                  Text(
                    _placeBusy
                        ? 'Mencari nama tempat…'
                        : (_place?.region.isNotEmpty ?? false)
                            ? _place!.region
                            : 'Nama wilayah tidak tersedia (butuh internet)',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          '${_lat.toStringAsFixed(6)}, ${_lng.toStringAsFixed(6)}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy, size: 18),
                        tooltip: 'Salin koordinat',
                        visualDensity: VisualDensity.compact,
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          await Clipboard.setData(ClipboardData(
                            text:
                                '${_lat.toStringAsFixed(6)}, ${_lng.toStringAsFixed(6)}',
                          ));
                          messenger.showSnackBar(
                            const SnackBar(content: Text('Koordinat disalin')),
                          );
                        },
                      ),
                    ],
                  ),
                  Text(formatDms(_lat, _lng), style: theme.textTheme.bodySmall),
                  if (cur != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        'Jarak dari lokasi saat ini: ${_distanceKm(cur.latitude, cur.longitude)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  if (_place != null && !_place!.isIndonesia)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        'Titik ini berada di luar Indonesia.',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.error),
                      ),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _activate,
                      icon: const Icon(Icons.check),
                      label: const Text('Gunakan lokasi ini'),
                    ),
                  ),
                  if (isOn)
                    SizedBox(
                      width: double.infinity,
                      child: TextButton(
                        onPressed: _busy ? null : _stop,
                        child: const Text('Kembali ke lokasi asli'),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),

          // ===== Kesiapan & kecocokan =====
          LocationInsightCard(
            lat: _lat,
            lng: _lng,
            webActive: isOn,
            mockActive: _mockActive,
            appSelected: _appSelected,
            proxy: state.activeProfile?.proxy ?? '',
            onOpenDeveloperSettings: NativeBridge.openDeveloperSettings,
          ),
          const SizedBox(height: 8),

          // ===== Lanjutan (disembunyikan) =====
          ExpansionTile(
            leading: const Icon(Icons.tune),
            title: const Text('Pilihan lain'),
            subtitle: const Text('Ketik koordinat, kota cepat, lokasi tersimpan'),
            childrenPadding: const EdgeInsets.only(bottom: 8),
            children: [
              SpringSwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Cari hanya di Indonesia'),
                value: _indonesiaOnly,
                onChanged: (v) => setState(() => _indonesiaOnly = v),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _latCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      decoration: const InputDecoration(labelText: 'Lintang (latitude)', isDense: true),
                      onSubmitted: (_) => _applyFromFields(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _lngCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      decoration: const InputDecoration(labelText: 'Bujur (longitude)', isDense: true),
                      onSubmitted: (_) => _applyFromFields(),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: _pasteCoords, child: const Text('Tempel koordinat')),
                  FilledButton.tonal(onPressed: _applyFromFields, child: const Text('Pindah ke titik ini')),
                ],
              ),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama lokasi (opsional)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Ketelitian posisi: ±${_accuracy.toStringAsFixed(0)} m (makin kecil makin tepat)',
                    style: theme.textTheme.bodySmall),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final a in accuracyPresets)
                    ChoiceChip(
                      label: Text('${a.$1} ±${a.$2.toStringAsFixed(0)} m'),
                      selected: _accuracy == a.$2,
                      onSelected: (_) => setState(() => _accuracy = a.$2),
                    ),
                ],
              ),
              Slider(
                value: _accuracy,
                min: 1,
                max: 100,
                divisions: 99,
                label: '±${_accuracy.toStringAsFixed(0)} m',
                onChanged: (v) => setState(() => _accuracy = v),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Lokasi tersimpan', style: theme.textTheme.titleSmall),
              ),
              if (state.savedLocations.isEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Belum ada. Pilih lokasi, lalu ketuk ikon penanda buku di kartu lokasi.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              for (final s in sortSavedLocations(state.savedLocations))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: IconButton(
                    tooltip: s.favorite ? 'Hapus dari favorit' : 'Jadikan favorit',
                    icon: Icon(
                      s.favorite ? Icons.star : Icons.star_border,
                      color: s.favorite ? Colors.amber.shade700 : null,
                    ),
                    onPressed: () => state.toggleSavedFavorite(s.id),
                  ),
                  title: Text(s.name),
                  subtitle: Text(s.coordLabel),
                  onTap: () => _setPoint(s.lat, s.lng, name: s.name),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Hapus lokasi tersimpan',
                    onPressed: () => state.removeSavedLocation(s.id),
                  ),
                ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Kota cepat', style: theme.textTheme.titleSmall),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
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
              ),
              const SizedBox(height: 8),
              SpringSwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ikon melayang di atas aplikasi lain'),
                subtitle: Text(_canOverlay
                    ? 'Tampil di atas aplikasi lain'
                    : 'Butuh izin "Tampil di atas aplikasi lain"'),
                value: _overlayActive,
                onChanged: _busy ? null : (_) => _toggleOverlay(),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.developer_mode),
                title: const Text('Izinkan WRT mengubah lokasi'),
                subtitle: const Text('Di pengaturan Android, pilih WRT sebagai aplikasi lokasi palsu'),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => NativeBridge.openDeveloperSettings(),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.settings_applications),
                title: const Text('Pengaturan WRT di Android'),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => NativeBridge.openAppSettings(),
              ),
              const SizedBox(height: 4),
              Text(
                'Di WRT Web, halaman menerima lokasi ini langsung. Untuk aplikasi lain, Android '
                'memakai test provider (ditandai mock; sebagian app dapat mendeteksi atau '
                'mengabaikannya). Bukan perubahan GPS fisik. Peta, pencarian, dan nama '
                'tempat memakai OpenStreetMap (tile + Nominatim) lewat internet.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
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
    ('Banda Aceh', 5.5483, 95.3238),
    ('Palembang', -2.9761, 104.7754),
    ('Yogyakarta', -7.7956, 110.3695),
    ('Pontianak', -0.0263, 109.3425),
    ('Balikpapan', -1.2379, 116.8529),
    ('Manado', 1.4748, 124.8421),
    ('Ambon', -3.6954, 128.1814),
    ('Kupang', -10.1772, 123.6070),
    ('Jayapura', -2.5337, 140.7181),
  ];
}
