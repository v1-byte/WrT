import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/device_catalog.dart';
import '../models/device_profile.dart';
import '../models/network_setup.dart';
import '../providers/app_state.dart';
import '../services/apply_profile.dart' show ApplyReport;
import '../services/device_profile_service.dart';
import '../services/ip_guard.dart';
import '../services/profile_strength.dart';
import '../widgets/apply_profile_button.dart';
import '../widgets/device_picker_sheet.dart';
import '../widgets/ip_picker_sheet.dart';
import 'network_setup_screen.dart';
import '../services/location_service.dart';
import '../widgets/profile_location_preview.dart';
import 'location_screen.dart';
import 'settings_screen.dart' show ProfileListScreen;

/// Setting profil: isi nama, IP, lokasi, dan email perangkat (login Chrome).
/// Setelah semua terisi dan disimpan, tampilkan profil. Profil lengkap dipakai
/// otomatis oleh WRT Web di setiap situs (nama perangkat + lokasi).
class DeviceProfileScreen extends StatefulWidget {
  /// Teks lokasi -> koordinat. Bisa diganti (mis. di tes); bawaan: cari di OSM.
  /// null = cari di OSM lewat rute proxy aplikasi (Pengaturan → Koneksi kecil).
  final Future<(double, double)?> Function(String text)? resolveLocation;

  /// true (bawaan): setiap kali disimpan, langsung diterapkan ke WRT Web,
  /// GPS sistem (WRT Droid), dan jaringan. false hanya di tes.
  final bool applyOnSave;

  const DeviceProfileScreen({
    super.key,
    this.resolveLocation,
    this.applyOnSave = true,
  });

  @override
  State<DeviceProfileScreen> createState() => _DeviceProfileScreenState();
}

class _DeviceProfileScreenState extends State<DeviceProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _ip = TextEditingController();
  final _location = TextEditingController();
  final _email = TextEditingController();

  bool _editing = true;
  bool _saving = false;
  DeviceProfile _profile = DeviceProfile.empty;

  @override
  void initState() {
    super.initState();
    _profile = context.read<AppState>().deviceProfile;
    _fill(_profile);
    _editing = !_profile.isComplete; // sudah lengkap -> langsung tampil profil
  }

  @override
  void dispose() {
    for (final c in [_name, _ip, _location, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(DeviceProfile p) {
    _name.text = p.name;
    _ip.text = p.ip;
    _location.text = p.location;
    _email.text = p.email;
  }

  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    final state = context.read<AppState>();
    setState(() => _saving = true);

    var p = DeviceProfile(
      name: _name.text,
      ip: _ip.text,
      location: _location.text,
      email: _email.text,
    ).trimmed();

    try {
      // Koordinat lokasi dicari agar situs bisa menerima posisi ini.
      // Teks lokasi tidak berubah -> pakai koordinat lama, tanpa cari ulang.
      // Pencarian dibatasi waktu: jaringan lambat tidak boleh membuat tombol
      // Simpan macet selamanya.
      if (_profile.hasCoords && _profile.location == p.location) {
        p = p.withCoords(_profile.lat, _profile.lng);
      } else {
        final custom = widget.resolveLocation;
        final lookup = custom != null
            ? custom(p.location)
            : DeviceProfileService.resolveLocation(
                p.location,
                fetcher: state.routedFetcher,
              );
        final c = await lookup.timeout(
          const Duration(seconds: 20),
          onTimeout: () => null,
        );
        if (c != null) p = p.withCoords(c.$1, c.$2);
      }

      await state.setDeviceProfile(p);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menyimpan profil: $e')),
      );
      return;
    }
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _profile = p;
      _editing = false;
      _saving = false;
    });
    if (widget.applyOnSave && p.isComplete) {
      await _applyEverywhere(state);
    }
  }

  /// Setelah disimpan, semua pengaturan langsung berlaku: WRT Web (lokasi,
  /// nama perangkat, proxy), GPS sistem (WRT Droid dan aplikasi lain), dan
  /// jaringan (proxy/DNS). Hasilnya ditampilkan jujur: apa yang berlaku dan
  /// apa yang belum.
  Future<void> _applyEverywhere(AppState state) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(
      content: Text('Menerapkan ke WRT Web dan WRT Droid…'),
      duration: Duration(seconds: 2),
    ));
    final ApplyReport report;
    try {
      report = await state.applyDeviceProfileEverywhere();
    } catch (e) {
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(
        content: Text('Profil tersimpan, tetapi belum bisa diterapkan: $e'),
      ));
      return;
    }
    NetworkApplyResult net;
    try {
      net = await state.applyNetworkSetup();
    } catch (e) {
      net = NetworkApplyResult(ok: false, notes: ['Jaringan belum diterapkan: $e']);
    }
    if (!mounted) return;
    messenger.hideCurrentSnackBar();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => ApplyReportSheet(report: report),
    );
    if (!mounted) return;
    if (net.done.isNotEmpty || net.notes.isNotEmpty) {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(net.ok ? 'Jaringan diterapkan' : 'Jaringan belum sepenuhnya berlaku',
                    style: Theme.of(ctx).textTheme.titleMedium),
                const SizedBox(height: 8),
                for (final d in net.done)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text('✓ $d'),
                  ),
                for (final n in net.notes)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text('• $n'),
                  ),
              ],
            ),
          ),
        ),
      );
    }
  }

  Future<void> _pickFromCatalog() async {
    final d = await showDevicePicker(context, selectedName: _name.text);
    if (d == null || !mounted) return;
    setState(() => _name.text = d.name);
  }

  /// Spesifikasi yang akan dipakai untuk [text]: kartu bila ada di katalog,
  /// catatan bila tidak, kosong bila belum diisi.
  Widget _specPreview(String text) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    final spec = findDeviceSpec(text);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: spec != null ? _specCard(spec) : _unknownModelNote(text.trim()),
    );
  }

  Widget _specCard(DeviceSpec s) {
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: const Icon(Icons.memory),
        title: Text('${s.name} · ${s.brand}'),
        subtitle: Text('User-Agent: ${s.uaModel}\n${s.summary}'),
        isThreeLine: true,
      ),
    );
  }

  Widget _unknownModelNote(String name) {
    return _status(
      Icons.info_outline,
      false,
      '"$name" tidak ada di katalog: hanya nama yang berubah di User-Agent; '
      'layar, core, dan RAM memakai profil identitas.',
    );
  }

  void _cancelEdit() {
    _fill(_profile);
    setState(() => _editing = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Setting profil')),
      body: _editing ? _buildForm() : _buildProfile(context),
    );
  }

  void _toast(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  /// Pemilih IP: IP keluar ponsel, IP dari Manajer Proxy, atau riwayat.
  Future<void> _pickIp() async {
    final picked = await showIpPickerSheet(context, current: _ip.text);
    if (picked == null || !mounted) return;
    setState(() => _ip.text = picked.ip);
    final app = context.read<AppState>();
    final pid = picked.proxyId;
    if (pid != null && pid != app.networkSetup.proxyId) {
      // IP proxy hanya lolos kunci IP bila proxy itu juga dipakai.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 8),
          content: const Text(
              'IP ini milik proxy yang belum dipilih. Pakai proxy ini juga?'),
          action: SnackBarAction(
            label: 'Pakai',
            onPressed: () async {
              await app.setNetworkSetup(app.networkSetup.copyWith(proxyId: pid));
              if (!mounted) return;
              _toast('Proxy dipilih. Tekan Terapkan di "Atur IP, proxy dan DNS".');
            },
          ),
        ),
      );
    } else if (!picked.verified) {
      _toast('IP ini belum teruji. Bila IP keluar berbeda, halaman akan diblokir.');
    }
  }

  Future<void> _pickLocationOnMap() async {
    final before = context.read<AppState>().activeLocation;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LocationScreen()),
    );
    if (!mounted) return;
    final a = context.read<AppState>().activeLocation;
    final changed = a != null &&
        (before == null ||
            (before.lat - a.lat).abs() > 1e-9 ||
            (before.lng - a.lng).abs() > 1e-9);
    if (changed) {
      setState(() => _location.text =
          '${a.lat.toStringAsFixed(5)}, ${a.lng.toStringAsFixed(5)}');
    }
  }

  Widget _buildForm() {
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Isi semua data perangkat, lalu simpan.'),
          const SizedBox(height: 16),
          TextFormField(
            controller: _name,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Nama perangkat',
              hintText: 'contoh: Pixel 8',
              prefixIcon: Icon(Icons.phone_android),
            ),
            validator: (v) => DeviceProfile.nameError(v ?? ''),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _pickFromCatalog,
            icon: const Icon(Icons.search),
            label: Text('Pilih dari katalog HP (${kDeviceCatalog.length} model)'),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _name,
            builder: (context, v, _) => _specPreview(v.text),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _ip,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'IP perangkat',
              hintText: 'contoh: 203.0.113.7 (IP publik = kunci IP)',
              prefixIcon: const Icon(Icons.lan_outlined),
              suffixIcon: IconButton(
                icon: const Icon(Icons.list_alt),
                tooltip: 'Pilih IP dari daftar',
                onPressed: _pickIp,
              ),
              helperText: 'IP publik dipakai sebagai kunci: halaman diblokir '
                  'bila IP keluar berbeda. IP pribadi (192.168…) hanya catatan.',
              helperMaxLines: 3,
            ),
            validator: (v) => DeviceProfile.ipError(v ?? ''),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _pickIp,
            icon: const Icon(Icons.format_list_bulleted),
            label: const Text('Pilih IP (IP keluar, proxy, riwayat)'),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _location,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'Lokasi perangkat',
              hintText: 'contoh: Jakarta, atau -6.2088, 106.8456',
              prefixIcon: const Icon(Icons.place_outlined),
              suffixIcon: IconButton(
                icon: const Icon(Icons.map_outlined),
                tooltip: 'Pilih di peta / cari tempat',
                onPressed: _pickLocationOnMap,
              ),
              helperText: 'Nama tempat dicari lewat internet saat disimpan.',
            ),
            validator: (v) => DeviceProfile.locationError(v ?? ''),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _location,
            builder: (context, v, _) {
              final c = LocationService.parseCoordinates(v.text);
              if (c == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ProfileLocationPreview(lat: c.$1, lng: c.$2),
              );
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _save(),
            decoration: const InputDecoration(
              labelText: 'Email perangkat (login di Chrome)',
              hintText: 'nama@gmail.com',
              prefixIcon: Icon(Icons.email_outlined),
            ),
            validator: (v) => DeviceProfile.emailError(v ?? ''),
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
            label: Text(_saving ? 'Menyimpan…' : 'Simpan'),
          ),
          if (_profile.isComplete) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _saving ? null : _cancelEdit,
              child: const Text('Batal'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProfile(BuildContext context) {
    final p = _profile;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Column(
            children: [
              _row(Icons.phone_android, 'Nama perangkat', p.name),
              const Divider(height: 1),
              _row(Icons.lan_outlined, 'IP perangkat', p.ip),
              const Divider(height: 1),
              _row(Icons.place_outlined, 'Lokasi perangkat', p.location),
              if (p.hasCoords)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: ProfileLocationPreview(lat: p.lat!, lng: p.lng!),
                ),
              const Divider(height: 1),
              _row(Icons.email_outlined, 'Email (login Chrome)', p.email),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _networkCard(context),
        const SizedBox(height: 8),
        _softwareCard(context),
        const SizedBox(height: 8),
        p.spec != null ? _specCard(p.spec!) : _unknownModelNote(p.name),
        const SizedBox(height: 16),
        Text('Yang terbaca situs di WRT Web', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        _status(Icons.check_circle_outline, true,
            'Nama perangkat: "${p.name}" dipakai sebagai model di User-Agent.'),
        p.hasCoords
            ? _status(Icons.check_circle_outline, true,
                'Lokasi: situs menerima posisi ${p.lat!.toStringAsFixed(4)}, '
                '${p.lng!.toStringAsFixed(4)}.')
            : _status(Icons.error_outline, false,
                'Lokasi: koordinat tidak ditemukan (offline atau nama kurang '
                'jelas), jadi situs belum menerima posisi ini. Tekan Ubah lalu '
                'isi nama yang lebih lengkap atau "lat, lng".'),
        isPublicIp(p.ip)
            ? _status(Icons.lock_outline, true,
                'Kunci IP: halaman hanya dimuat bila IP keluar sama dengan '
                '${p.ip} (butuh Penjaga IP aktif di Pengaturan). IP itu sendiri '
                'hanya bisa diubah lewat Proxy di profil identitas.')
            : _status(Icons.info_outline, false,
                'IP: bukan IP publik, jadi hanya catatan; situs tetap melihat IP '
                'jaringan yang aktif. Isi IP publik untuk mengaktifkan kunci IP, '
                'dan Proxy di profil identitas untuk mengubah IP.'),
        _status(Icons.info_outline, false,
            'Email: hanya catatan profil. Situs tidak bisa membaca akun login '
            'Chrome, dan WRT tidak mengirimkannya.'),
        const SizedBox(height: 16),
        _buildStrength(context, p),
        const SizedBox(height: 16),
        Text(
          'Setiap kali disimpan, pengaturan ini langsung diterapkan ke WRT Web '
          'dan WRT Droid, lalu menjelaskan apa yang berlaku dan apa yang tidak.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => setState(() => _editing = true),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Ubah'),
        ),
      ],
    );
  }

  Widget _networkCard(BuildContext context) {
    final app = context.watch<AppState>();
    final n = app.networkSetup;
    final proxy = app.proxies.where((e) => e.id == n.proxyId).firstOrNull;
    final proxyText = proxy == null
        ? 'Tanpa proxy'
        : '${proxy.label}${proxy.exitIp != null ? ' · IP ${proxy.exitIp}' : ''}';
    return Card(
      child: Column(
        children: [
          _row(Icons.vpn_lock, 'Mode jaringan',
              n.mode == NetworkMode.vpn ? 'VPN lokal' : 'Tanpa VPN'),
          const Divider(height: 1),
          _row(Icons.swap_horiz, 'IP keluar / proxy', proxyText),
          const Divider(height: 1),
          _row(Icons.dns_outlined, 'DNS publik',
              n.dnsServers.isEmpty ? 'Belum diatur' : n.dnsServers.join(', ')),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('Atur IP, proxy dan DNS'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const NetworkSetupScreen()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _softwareCard(BuildContext context) {
    final state = context.watch<AppState>();
    final ap = state.activeProfile;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.manage_accounts_outlined),
        title: const Text('Profil identitas (software & browser)'),
        subtitle: Text(ap == null
            ? '${state.profiles.length} profil · belum ada yang aktif. Tambah, edit, atau pilih.'
            : 'Aktif: ${ap.name} · ${state.profiles.length} profil. Tambah, edit, hapus; '
                'User-Agent, Android, bahasa, zona waktu, layar.'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const ProfileListScreen()),
        ),
      ),
    );
  }

  Widget _buildStrength(BuildContext context, DeviceProfile p) {
    final theme = Theme.of(context);
    final state = context.watch<AppState>();
    final ap = state.activeProfile;
    final strength = assessProfile(
      profile: p,
      ipGuardOn: state.ipGuardEnabled,
      proxyActive: ap != null && ap.hasProxy,
      autoApply: true, // penerapan kini wajib
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Kekuatan profil', style: theme.textTheme.titleSmall),
            const Spacer(),
            Text('${strength.okCount}/${strength.total}',
                style: theme.textTheme.titleSmall),
          ],
        ),
        const SizedBox(height: 8),
        for (final c in strength.checks)
          _status(
            c.level == StrengthLevel.ok
                ? Icons.check_circle_outline
                : Icons.error_outline,
            c.level == StrengthLevel.ok,
            '${c.title}: ${c.detail}',
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.lock_outline),
          title: const Text('Wajib di WRT Web & WRT Droid'),
          subtitle: const Text(
            'Situs dan aplikasi hanya dibuka dengan lokasi & IP custom ini. '
            'Bila lokasi tiruan belum aktif atau IP belum sama, WRT tidak '
            'membukanya.',
          ),
        ),
      ],
    );
  }

  Widget _status(IconData icon, bool ok, String text) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: ok ? scheme.primary : scheme.outline),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }

  Widget _row(IconData icon, String label, String value) {
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      subtitle: SelectableText(value),
    );
  }
}
