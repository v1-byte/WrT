import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/identity_profile.dart';
import '../providers/app_state.dart';
import '../services/locale_map.dart';
import '../utils/url_policy.dart';
import '../widgets/device_picker_sheet.dart';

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
  }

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

  Future<void> _save() async {
    final proxy = _proxy.text.trim();
    if (!UrlPolicy.isValidProxy(proxy)) {
      setState(() => _proxyError = 'Format proxy: host:port atau [IPv6]:port');
      return;
    }
    setState(() => _proxyError = null);

    final updated = widget.profile.copyWith(
      name: _name.text.trim().isEmpty ? 'Profil' : _name.text.trim(),
      userAgent: _ua.text.trim(),
      deviceModel: _model.text.trim(),
      androidVersion: _androidVer.text.trim(),
      platform: _platform.text.trim(),
      language: localeForTimezone(_tz.text.trim()) ??
          (_lang.text.trim().isEmpty ? 'id-ID' : _lang.text.trim()),
      proxyId: _proxyId,
      timezone: _tz.text.trim().isEmpty ? 'Asia/Jakarta' : _tz.text.trim(),
      proxy: proxy,
      screenWidth: int.tryParse(_width.text) ?? 412,
      screenHeight: int.tryParse(_height.text) ?? 915,
      cores: int.tryParse(_cores.text) ?? 8,
      memoryGb: int.tryParse(_mem.text) ?? 8,
      canvasSeed: int.tryParse(_seed.text) ?? 1,
      blockWebRtc: _blockRtc,
      javaScriptEnabled: _jsEnabled,
    ).sanitized();

    await context.read<AppState>().saveProfile(updated);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profil disimpan')),
      );
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit profil'),
        actions: [
          TextButton(onPressed: _save, child: const Text('Simpan')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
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
                  decoration: const InputDecoration(
                    labelText: 'Model perangkat',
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
                  keyboardType: TextInputType.number,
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
                  decoration: const InputDecoration(
                    labelText: 'Timezone',
                    border: OutlineInputBorder(),
                    hintText: 'Asia/Jakarta',
                  ),
                ),
              ),
            ],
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
                  'Cadangan mengikuti urutan daftar.',
            ),
            items: [
              const DropdownMenuItem(value: '', child: Text('Tidak dipakai')),
              for (final e in context.read<AppState>().proxies)
                DropdownMenuItem(value: e.id, child: Text(e.label)),
            ],
            onChanged: (v) => setState(() => _proxyId = v ?? ''),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _proxy,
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
                child: TextField(
                  controller: _width,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Lebar',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _height,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Tinggi',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _cores,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Cores',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _mem,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Memory (GB)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _seed,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Canvas seed',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            title: const Text('Blokir WebRTC'),
            subtitle: const Text('Cegah kebocoran IP lewat WebRTC'),
            value: _blockRtc,
            onChanged: (v) => setState(() => _blockRtc = v),
          ),
          SwitchListTile(
            title: const Text('JavaScript aktif'),
            subtitle: const Text('Matikan hanya jika perlu (banyak situs rusak)'),
            value: _jsEnabled,
            onChanged: (v) => setState(() => _jsEnabled = v),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save),
            label: const Text('Simpan profil'),
          ),
        ],
      ),
    );
  }
}
