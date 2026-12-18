import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/identity_profile.dart';
import '../providers/app_state.dart';
import '../services/ip_guard.dart' show lookupTimezoneInfo;
import '../services/proxy_catalog.dart';
import '../services/locale_map.dart';
import '../utils/url_policy.dart';
import '../widgets/device_picker_sheet.dart';
import '../widgets/spring_switch.dart';

class ProfileEditScreen extends StatefulWidget {
  final IdentityProfile profile;

  const ProfileEditScreen({super.key, required this.profile});

  @override
  State<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends State<ProfileEditScreen> {
  late TextEditingController _name;
  late TextEditingController _ua;
  late TextEditingController _model;
  late TextEditingController _androidVer;
  late TextEditingController _platform;
  late TextEditingController _lang;
  late TextEditingController _tz;
  late TextEditingController _proxy;
  late TextEditingController _width;
  late TextEditingController _height;
  late TextEditingController _cores;
  late TextEditingController _mem;
  late TextEditingController _seed;
  late bool _blockRtc;
  late bool _jsEnabled;
  String? _proxyError;
  late String _proxyId = widget.profile.proxyId;
  bool _saving = false;
  bool _tzBusy = false;

  /// Pesan galat per kolom angka/zona waktu ('tz', 'width', 'height', ...).
  final Map<String, String> _err = {};

  /// Isi form saat dibuka (dan setelah berhasil disimpan), untuk mendeteksi
  /// perubahan yang belum disimpan.
  late String _initial;

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    _name = TextEditingController(text: p.name);
    _ua = TextEditingController(text: p.userAgent);
    _model = TextEditingController(text: p.deviceModel);
    _androidVer = TextEditingController(text: p.androidVersion);
    _platform = TextEditingController(text: p.platform);
    _lang = TextEditingController(text: p.language);
    _tz = TextEditingController(text: p.timezone);
    _proxy = TextEditingController(text: p.proxy);
    _width = TextEditingController(text: '${p.screenWidth}');
    _height = TextEditingController(text: '${p.screenHeight}');
    _cores = TextEditingController(text: '${p.cores}');
    _mem = TextEditingController(text: '${p.memoryGb}');
    _seed = TextEditingController(text: '${p.canvasSeed}');
    _blockRtc = p.blockWebRtc;
    _jsEnabled = p.javaScriptEnabled;
    // Bahasa mengikuti zona waktu: perbarui seketika, bukan baru saat disimpan.
    _tz.addListener(_syncLang);
    _initial = _snapshot();
  }

  void _syncLang() {
    final l = localeForTimezone(_tz.text);
    if (l != null && _lang.text != l) _lang.text = l;
  }

  String _snapshot() => jsonEncode([
        _name.text, _ua.text, _model.text, _androidVer.text, _platform.text,
        _lang.text, _tz.text, _proxy.text, _width.text, _height.text,
        _cores.text, _mem.text, _seed.text, _blockRtc, _jsEnabled, _proxyId,
      ]);

  @override
  void dispose() {
    for (final c in [
      _name, _ua, _model, _androidVer, _platform, _lang, _tz, _proxy,
      _width, _height, _cores, _mem, _seed,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Isi model, versi Android, layar, core, dan RAM dari satu HP katalog.
  /// User-Agent manual dikosongkan agar model ini yang dipakai.
  Future<void> _pickFromCatalog() async {
    final d = await showDevicePicker(context, selectedName: _model.text);
    if (d == null || !mounted) return;
    setState(() {
      _model.text = d.uaModel;
      _androidVer.text = d.androidVersion;
      _width.text = '${d.screenWidth}';
      _height.text = '${d.screenHeight}';
      _cores.text = '${d.cores}';
      _mem.text = '${d.memoryGb}';
      _ua.clear();
    });
  }

  /// Membaca form, memeriksa semua kolom, dan menampilkan galat di tempatnya.
  /// Mengembalikan null bila ada yang tidak valid (tidak ada nilai yang diam-diam
  /// diganti atau dipotong).
  IdentityProfile? _build() {
    final errs = <String, String>{};
    String? proxyErr;

    final proxy = _proxy.text.trim();
    if (!UrlPolicy.isValidProxy(proxy)) {
      proxyErr = 'Format proxy: host:port atau [IPv6]:port';
    }

    final tz = _tz.text.trim();
    if (tz.isNotEmpty && !IdentityProfile.isValidTimezone(tz)) {
      errs['tz'] = 'Contoh: Asia/Jakarta';
    }

    int? readInt(TextEditingController c, String key, int min, int max) {
      final v = int.tryParse(c.text.trim());
      if (v == null || v < min || v > max) {
        errs[key] = 'Isi angka $min–$max';
        return null;
      }
      return v;
    }

    final w = readInt(_width, 'width', 240, 8192);
    final h = readInt(_height, 'height', 320, 16384);
    final c = readInt(_cores, 'cores', 1, 64);
    final m = readInt(_mem, 'mem', 1, 128);
    final sd = readInt(_seed, 'seed', 0, 2147483647);

    setState(() {
      _proxyError = proxyErr;
      _err
        ..clear()
        ..addAll(errs);
    });
    if (proxyErr != null || errs.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Periksa kolom yang ditandai merah')),
      );
      return null;
    }

    final name = _name.text.trim();
    return widget.profile
        .copyWith(
          name: name.isEmpty ? 'Profil' : name,
          userAgent: _ua.text.trim(),
          deviceModel: _model.text.trim(),
          androidVersion: _androidVer.text.trim(),
          platform: _platform.text.trim(),
          language: localeForTimezone(tz) ??
              (_lang.text.trim().isEmpty ? 'id-ID' : _lang.text.trim()),
          proxyId: _proxyId,
          timezone: tz.isEmpty ? 'Asia/Jakarta' : tz,
          proxy: proxy,
          screenWidth: w!,
          screenHeight: h!,
          cores: c!,
          memoryGb: m!,
          canvasSeed: sd!,
          blockWebRtc: _blockRtc,
          javaScriptEnabled: _jsEnabled,
        )
        .sanitized();
  }

  Future<void> _save() async {
    if (_saving) return; // cegah simpan ganda (tombol atas + tombol bawah)
    final updated = _build();
    if (updated == null) return;
    setState(() => _saving = true);
    try {
      await context.read<AppState>().saveProfile(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menyimpan profil: $e')),
      );
      return;
    }
    if (!mounted) return;
    _initial = _snapshot();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Profil disimpan')),
    );
    Navigator.pop(context);
  }

  /// Kembali dengan konfirmasi bila ada perubahan yang belum disimpan.
  Future<void> _onPop(bool didPop, Object? result) async {
    if (didPop) return;
    if (_snapshot() == _initial) {
      Navigator.pop(context);
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Buang perubahan?'),
        content: const Text('Perubahan pada profil ini belum disimpan.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Lanjut edit'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Buang'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.pop(context);
  }

  Widget _numField(TextEditingController c, String label, String key) =>
      TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(10),
        ],
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          errorText: _err[key],
        ),
        onChanged: (_) {
          if (_err.containsKey(key)) setState(() => _err.remove(key));
        },
      );

  Future<void> _tzFromLocation() async {
    final loc = context.read<AppState>().activeLocation;
    if (loc == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Belum ada lokasi aktif. Pilih lokasi di Setting profil dulu.'),
      ));
      return;
    }
    setState(() => _tzBusy = true);
    final info = await lookupTimezoneInfo(loc.lat, loc.lng, proxy: '');
    if (!mounted) return;
    setState(() {
      _tzBusy = false;
      if (info != null) _tz.text = info.id;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(info == null
          ? 'Zona waktu tidak ditemukan (butuh internet).'
          : 'Zona waktu diisi: ${info.id}'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _onPop,
      child: Scaffold(
      appBar: AppBar(
        title: const Text('Edit profil'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: const Text('Simpan'),
          ),
        ],
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            inputFormatters: [LengthLimitingTextInputFormatter(40)],
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Nama profil',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _pickFromCatalog,
            icon: const Icon(Icons.search),
            label: const Text('Isi dari katalog HP'),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _model,
                  inputFormatters: [LengthLimitingTextInputFormatter(40)],
                  decoration: const InputDecoration(
                    labelText: 'Nama / model perangkat HP',
                    border: OutlineInputBorder(),
                    hintText: 'SM-S918B / Pixel 8',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _androidVer,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                    LengthLimitingTextInputFormatter(8),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Versi Android',
                    border: OutlineInputBorder(),
                    hintText: '14',
                  ),
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Text(
              'Kosongkan model = pakai User-Agent bawaan WebView. Bila User-Agent '
              'di bawah diisi manual, kolom model dan versi diabaikan.',
              style: TextStyle(fontSize: 12),
            ),
          ),
          TextField(
            controller: _ua,
            inputFormatters: [LengthLimitingTextInputFormatter(512)],
            decoration: const InputDecoration(
              labelText: 'User-Agent manual (opsional, menimpa model)',
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
            maxLines: 3,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _platform,
            inputFormatters: [LengthLimitingTextInputFormatter(64)],
            decoration: const InputDecoration(
              labelText: 'Platform',
              border: OutlineInputBorder(),
              hintText: 'Linux armv81 / Android',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _lang,
                  enabled: false,
                  decoration: const InputDecoration(
                    labelText: 'Bahasa (otomatis)',
                    border: OutlineInputBorder(),
                    helperText: 'Mengikuti zona waktu/lokasi',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _tz,
                  inputFormatters: [LengthLimitingTextInputFormatter(80)],
                  onChanged: (_) {
                    if (_err.containsKey('tz')) setState(() => _err.remove('tz'));
                  },
                  decoration: InputDecoration(
                    labelText: 'Timezone',
                    border: const OutlineInputBorder(),
                    hintText: 'Asia/Jakarta',
                    errorText: _err['tz'],
                  ),
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _tzBusy ? null : _tzFromLocation,
              icon: _tzBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.travel_explore),
              label: const Text('Isi zona waktu dari lokasi aktif'),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: context.read<AppState>().proxies.any((e) => e.id == _proxyId)
                ? _proxyId
                : '',
            decoration: const InputDecoration(
              labelText: 'Proxy dari daftar (Manajer Proxy)',
              border: OutlineInputBorder(),
              helperText: 'Bila dipilih, menggantikan kolom proxy di bawah. '
                  'Urut dari yang terdekat ke lokasi aktif (★ = terdekat). '
                  'Cadangan mengikuti urutan daftar.',
            ),
            items: [
              const DropdownMenuItem(value: '', child: Text('Tidak dipakai')),
              for (final r in ProxyCatalog.sorted(
                context.read<AppState>().proxies,
                context.read<AppState>().activeLocation,
              ).indexed)
                DropdownMenuItem(
                  value: r.$2.entry.id,
                  child: Text(
                    (r.$1 == 0 && r.$2.km != null ? '★ ' : '') + r.$2.text,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) => setState(() => _proxyId = v ?? ''),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _proxy,
            inputFormatters: [LengthLimitingTextInputFormatter(256)],
            onChanged: (_) {
              if (_proxyError != null) setState(() => _proxyError = null);
            },
            decoration: InputDecoration(
              labelText: 'Proxy (host:port)',
              border: const OutlineInputBorder(),
              hintText: 'contoh: 127.0.0.1:8080',
              errorText: _proxyError,
              helperText: 'Kosong = tanpa proxy. Dukungan penuh tergantung WebView.',
            ),
          ),
          const SizedBox(height: 16),
          Text('Layar & perangkat', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _numField(_width, 'Lebar', 'width'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _numField(_height, 'Tinggi', 'height'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _numField(_cores, 'Cores', 'cores'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _numField(_mem, 'Memory (GB)', 'mem'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _numField(_seed, 'Canvas seed', 'seed'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SpringSwitchListTile(
            title: const Text('Blokir WebRTC'),
            subtitle: const Text('Cegah kebocoran IP lewat WebRTC'),
            value: _blockRtc,
            onChanged: (v) => setState(() => _blockRtc = v),
          ),
          SpringSwitchListTile(
            title: const Text('JavaScript aktif'),
            subtitle: const Text('Matikan hanya jika perlu (banyak situs rusak)'),
            value: _jsEnabled,
            onChanged: (v) => setState(() => _jsEnabled = v),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save),
            label: const Text('Simpan profil'),
          ),
        ],
      ),
    ));
  }
}
