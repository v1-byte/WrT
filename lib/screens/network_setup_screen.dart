import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/dns_catalog.dart';
import '../models/network_setup.dart';
import '../models/proxy_entry.dart';
import '../providers/app_state.dart';
import '../services/native_bridge.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive.dart';
import 'proxy_manager_screen.dart';

/// Setting jaringan: pilih proxy (IP keluar), DNS publik, dan mode
/// (tanpa VPN / VPN lokal), lalu terapkan.
class NetworkSetupScreen extends StatefulWidget {
  const NetworkSetupScreen({super.key});

  @override
  State<NetworkSetupScreen> createState() => _NetworkSetupScreenState();
}

class _NetworkSetupScreenState extends State<NetworkSetupScreen> {
  final _dns1 = TextEditingController();
  final _dns2 = TextEditingController();
  final _manual = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  bool _applying = false;
  NetworkApplyResult? _result;
  Map<String, dynamic> _vpn = {};
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>().networkSetup;
    _dns1.text = s.dnsPrimary;
    _dns2.text = s.dnsSecondary;
    _refreshVpn();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _refreshVpn());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _dns1.dispose();
    _dns2.dispose();
    _manual.dispose();
    super.dispose();
  }

  Future<void> _refreshVpn() async {
    final st = await NativeBridge.vpnStatus();
    if (!mounted) return;
    setState(() => _vpn = st);
  }

  AppState get _app => context.read<AppState>();

  void _update(NetworkSetup s) {
    _app.setNetworkSetup(s);
  }

  void _onDnsTyped() {
    _update(_app.networkSetup.copyWith(
      dnsPresetId: kDnsCustomId,
      dnsPrimary: _dns1.text.trim(),
      dnsSecondary: _dns2.text.trim(),
    ));
  }

  void _pickPreset(DnsPreset p) {
    _dns1.text = p.primary;
    _dns2.text = p.secondary;
    _update(_app.networkSetup.withPreset(p));
  }

  Future<void> _addManual() async {
    final parsed = parseProxyText(_manual.text);
    if (parsed == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Format salah. Contoh: 203.0.113.5:8080 atau http://host:3128'),
      ));
      return;
    }
    final saved = await _app.saveProxyEntry(
      ProxyEntry(id: '', scheme: parsed.scheme, host: parsed.host, port: parsed.port),
      creds: parsed.credentials,
    );
    if (!mounted) return;
    _manual.clear();
    _update(_app.networkSetup.copyWith(proxyId: saved.id));
  }

  Future<void> _apply() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _applying = true;
      _result = null;
    });
    final r = await _app.applyNetworkSetup();
    await _refreshVpn();
    if (!mounted) return;
    setState(() {
      _applying = false;
      _result = r;
    });
  }

  Future<void> _stopVpn() async {
    await _app.stopNetworkVpn();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await _refreshVpn();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.networkSetup;
    final theme = Theme.of(context);
    final vpnMode = s.mode == NetworkMode.vpn;
    final selectedProxy = app.proxies.where((e) => e.id == s.proxyId).firstOrNull;
    final fullTunnel = vpnMode && usesTun2SocksFullTunnel(selectedProxy);
    final running = _vpn['running'] == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Setting jaringan')),
      body: ContentWidth(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(AppSpace.m),
            children: [
              if (running) _vpnStatusCard(theme),
              Text('Mode', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpace.s),
              SegmentedButton<NetworkMode>(
                segments: const [
                  ButtonSegment(
                    value: NetworkMode.webview,
                    icon: Icon(Icons.public),
                    label: Text('Tanpa VPN'),
                  ),
                  ButtonSegment(
                    value: NetworkMode.vpn,
                    icon: Icon(Icons.vpn_lock),
                    label: Text('VPN lokal'),
                  ),
                ],
                selected: {s.mode},
                onSelectionChanged: (v) => _update(s.copyWith(mode: v.first)),
              ),
              const SizedBox(height: AppSpace.s),
              Text(
                vpnMode
                  ? fullTunnel
                      ? 'Proxy SOCKS5 yang dipilih memakai mesin tun2socks: rute IPv4 dan '
                          'IPv6 aplikasi diteruskan melalui proxy. Aplikasi WRT sendiri '
                          'dikecualikan agar koneksi ke proxy tidak berputar. Server SOCKS5 '
                          'perlu mendukung UDP untuk aplikasi yang memerlukannya. Ping/ICMP '
                          'tidak diteruskan; akses ke jaringan lokal mungkin tidak tersedia.'
                        : 'VPN lokal tanpa SOCKS5 hanya menangani DNS IPv4 UDP/53. Proxy sistem '
                            'Android (10+) hanya HTTP tanpa login dan hanya dipakai aplikasi '
                            'yang mengikuti proxy sistem; aplikasi lain tetap memakai IP biasa. '
                            'HTTPS dan proxy berlogin hanya berlaku di WRT Web. Pilih SOCKS5 '
                            'untuk mengaktifkan tun2socks dengan rute IPv4/IPv6.'
                    : 'Tanpa VPN: proxy hanya berlaku di WRT Web. Aplikasi lain tidak '
                        'berubah, dan DNS tidak bisa diatur per aplikasi.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpace.l),
              _proxySection(app, s, theme, vpnMode),
              const SizedBox(height: AppSpace.l),
              _dnsSection(s, theme, vpnMode, fullTunnel),
              const SizedBox(height: AppSpace.l),
              FilledButton.icon(
                onPressed: _applying
                    ? null
                    : () {
                        if (_formKey.currentState?.validate() ?? false) _apply();
                      },
                icon: _applying
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check),
                label: Text(_applying ? 'Menerapkan…' : 'Terapkan'),
              ),
              if (running) ...[
                const SizedBox(height: AppSpace.s),
                OutlinedButton.icon(
                  onPressed: _stopVpn,
                  icon: const Icon(Icons.power_settings_new),
                  label: const Text('Matikan VPN'),
                ),
              ],
              if (_result != null) ...[
                const SizedBox(height: AppSpace.m),
                _resultCard(_result!, theme),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _vpnStatusCard(ThemeData theme) {
    final dns = (_vpn['dns'] as List?)?.join(', ') ?? '-';
    final proxy = _vpn['proxy'] as String?;
    final fullTunnel = _vpn['fullTunnel'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.m),
      child: AppCard(
        color: theme.colorScheme.primaryContainer,
        child: Row(
          children: [
            const Icon(Icons.vpn_lock),
            const SizedBox(width: AppSpace.m),
            Expanded(
              child: Text(
                fullTunnel
                    ? 'VPN lokal tun2socks menyala\nProxy SOCKS5: ${proxy ?? '-'}\n'
                        'Rute IPv4 dan IPv6 diarahkan melalui tunnel; WRT sendiri dikecualikan. '
                        'Ping/ICMP dan jaringan lokal mungkin tidak tersedia.'
                    : 'VPN lokal menyala\nDNS: $dns\n'
                        'Proxy sistem: ${proxy ?? 'tidak dipasang'}\n'
                        'Pencarian nama dialihkan: ${_vpn['queries'] ?? 0}'
                        ' (gagal: ${_vpn['failures'] ?? 0})',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _proxySection(AppState app, NetworkSetup s, ThemeData theme, bool vpnMode) {
    final entries = app.proxies;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('IP keluar (katalog proxy)', style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpace.xs),
        Text(
          'IP yang dilihat situs adalah IP proxy yang Anda pilih. WRT tidak menyediakan '
          'proxy bawaan: tambahkan proxy milik Anda, lalu pilih di sini.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: AppSpace.s),
        _choiceTile(
          selected: s.proxyId.isEmpty,
          title: 'Tanpa proxy (IP jaringan biasa)',
          onTap: () => _update(s.copyWith(proxyId: '')),
        ),
        for (final e in entries) _proxyTile(e, s, vpnMode),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.s),
            child: Text(
              'Daftar proxy masih kosong. Tambahkan di bawah.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: AppSpace.s),
        TextField(
          controller: _manual,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: 'Tambah proxy manual',
            hintText: 'host:port atau user:sandi@host:port',
            prefixIcon: const Icon(Icons.add_link),
            suffixIcon: IconButton(
              tooltip: 'Tambahkan dan pilih',
              icon: const Icon(Icons.add),
              onPressed: _addManual,
            ),
          ),
          onSubmitted: (_) => _addManual(),
        ),
        const SizedBox(height: AppSpace.xs),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ProxyManagerScreen()),
            ),
            icon: const Icon(Icons.dns_outlined),
            label: const Text('Kelola Daftar proxy (tes, urutan, hapus)'),
          ),
        ),
      ],
    );
  }

  Widget _proxyTile(ProxyEntry e, NetworkSetup s, bool vpnMode) {
    final parts = <String>[
      '${e.scheme.name.toUpperCase()} ${e.host}:${e.port}',
      if (e.exitIp != null) 'IP keluar ${e.exitIp}${e.exitCountry != null ? ' (${e.exitCountry})' : ''}',
      if (e.healthy == true) 'sehat',
      if (e.healthy == false) 'gagal tes',
      if (!e.enabled) 'nonaktif',
    ];
    final socksTunnel = vpnMode && usesTun2SocksFullTunnel(e);
    final problem = vpnMode && !socksTunnel ? vpnProxyProblem(e) : null;
    return _choiceTile(
      selected: s.proxyId == e.id,
      title: e.label,
      subtitle: [
        parts.join(' · '),
        if (socksTunnel)
          'VPN: tun2socks meneruskan rute IPv4/IPv6 melalui SOCKS5; UDP perlu didukung server.',
        if (problem != null) 'Catatan VPN: $problem',
      ].join('\n'),
      onTap: () => _update(s.copyWith(proxyId: e.id)),
    );
  }

  Widget _choiceTile({
    required bool selected,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      selected: selected,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        color: selected ? scheme.primary : null,
      ),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      onTap: onTap,
    );
  }

  Widget _dnsSection(NetworkSetup s, ThemeData theme, bool vpnMode, bool fullTunnel) {
    final preset = dnsPresetById(s.dnsPresetId);
    final privateHost = preset?.privateDnsHost;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('DNS publik', style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpace.xs),
        Text(
          vpnMode
              ? fullTunnel
                  ? 'Pilih resolver IPv4. DNS perangkat dan lalu lintas IPv4/IPv6 '
                      'diteruskan melalui SOCKS5; kueri UDP memerlukan dukungan UDP '
                      'di server proxy. Alamat katalog milik penyedia dan belum diuji '
                      'dari aplikasi.'
                  : 'Pilih saran atau ketik sendiri (IPv4). VPN hanya mengalihkan kueri '
                      'DNS UDP/53 yang memakai DNS VPN; DNS lewat TCP/53 dan IPv6 belum '
                      'ditangani. Private DNS Android dengan nama host tertentu mengalahkan '
                      'DNS ini—ubah ke Mati atau Otomatis. Alamat katalog milik penyedia '
                      'dan belum diuji dari aplikasi.'
              : 'Tanpa VPN, DNS tidak bisa dipasang dari aplikasi. Pilihan ini dipakai '
                  'saat Anda memakai VPN lokal; untuk sekarang, salin nama host Private '
                  'DNS di bawah ke pengaturan HP. Alamat katalog milik penyedia dan '
                  'belum diuji dari aplikasi.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: AppSpace.s),
        Wrap(
          spacing: AppSpace.s,
          runSpacing: AppSpace.s,
          children: [
            for (final p in kDnsPresets)
              ChoiceChip(
                label: Text(p.name),
                selected: s.dnsPresetId == p.id,
                onSelected: (_) => _pickPreset(p),
              ),
            ChoiceChip(
              label: const Text('Ketik sendiri'),
              selected: s.dnsPresetId == kDnsCustomId,
              onSelected: (_) => _update(s.copyWith(dnsPresetId: kDnsCustomId)),
            ),
          ],
        ),
        if (preset != null) ...[
          const SizedBox(height: AppSpace.xs),
          Text(preset.note, style: theme.textTheme.bodySmall),
        ],
        const SizedBox(height: AppSpace.s),
        TextFormField(
          controller: _dns1,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'DNS utama',
            hintText: '1.1.1.1',
            prefixIcon: Icon(Icons.dns_outlined),
          ),
          validator: (v) => dnsAddressError(v ?? '', required: vpnMode),
          onChanged: (_) => _onDnsTyped(),
        ),
        const SizedBox(height: AppSpace.s),
        TextFormField(
          controller: _dns2,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'DNS cadangan (opsional)',
            hintText: '1.0.0.1',
            prefixIcon: Icon(Icons.dns_outlined),
          ),
          validator: (v) => dnsAddressError(v ?? ''),
          onChanged: (_) => _onDnsTyped(),
        ),
        if (!vpnMode && privateHost != null) ...[
          const SizedBox(height: AppSpace.s),
          OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: privateHost));
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text('Disalin: $privateHost. Tempel di Pengaturan '
                    '→ Jaringan → Private DNS.'),
              ));
            },
            icon: const Icon(Icons.copy),
            label: Text('Salin nama host Private DNS ($privateHost)'),
          ),
        ],
      ],
    );
  }

  Widget _resultCard(NetworkApplyResult r, ThemeData theme) {
    final scheme = theme.colorScheme;
    return AppCard(
      color: r.ok ? scheme.surfaceContainerLow : scheme.errorContainer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(r.ok ? 'Hasil penerapan' : 'Belum berhasil',
              style: theme.textTheme.titleSmall),
          const SizedBox(height: AppSpace.s),
          for (final d in r.done)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.check_circle_outline, size: 18),
                  const SizedBox(width: AppSpace.s),
                  Expanded(child: Text(d)),
                ],
              ),
            ),
          for (final n in r.notes)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, size: 18),
                  const SizedBox(width: AppSpace.s),
                  Expanded(child: Text(n)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
