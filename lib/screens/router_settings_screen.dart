import 'package:flutter/material.dart';
import '../services/native_bridge.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive.dart';

/// Alamat dan login router (Huawei HiLink) untuk bagian "Kecepatan WiFi" di kolom W Engine.
/// Kata sandi hanya disimpan terenkripsi di ponsel (Keystore) dan hanya dikirim ke alamat router ini.
class RouterSettingsScreen extends StatefulWidget {
  const RouterSettingsScreen({super.key});

  @override
  State<RouterSettingsScreen> createState() => _RouterSettingsScreenState();
}

class _RouterSettingsScreenState extends State<RouterSettingsScreen> {
  final _user = TextEditingController(text: 'admin');
  final _pass = TextEditingController();
  String _host = NativeBridge.routerHosts.first;
  bool _hasPassword = false;
  bool _clearPassword = false;
  bool _loading = true;
  bool _hide = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final c = await NativeBridge.routerConfig();
    if (!mounted) return;
    setState(() {
      final h = c['host'] as String?;
      if (h != null && NativeBridge.routerHosts.contains(h)) _host = h;
      _user.text = (c['user'] as String?)?.isNotEmpty == true ? c['user'] as String : 'admin';
      _hasPassword = c['hasPassword'] == true;
      _loading = false;
    });
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    // Kosong + tidak minta hapus = biarkan kata sandi tersimpan.
    final String? password = _clearPassword
        ? ''
        : (_pass.text.isEmpty ? null : _pass.text);
    final ok = await NativeBridge.setRouterConfig(
      host: _host,
      user: _user.text.trim(),
      password: password,
    );
    if (!mounted) return;
    if (ok) {
      setState(() {
        if (_clearPassword) _hasPassword = false;
        if (_pass.text.isNotEmpty) _hasPassword = true;
        _clearPassword = false;
        _pass.clear();
      });
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok
          ? 'Tersimpan. Buka W Engine › Kecepatan WiFi lalu ketuk Periksa.'
          : 'Belum tersimpan. Coba lagi.'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Router (Kecepatan WiFi)')),
      body: ContentWidth(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(AppSpace.m),
                children: [
                  Text(
                    'Dipakai bagian "Kecepatan WiFi" di W Engine untuk mempercepat WiFi '
                    'router Huawei (halaman http://192.168.8.1). HP harus terhubung ke WiFi router itu.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpace.l),
                  Text('Alamat router', style: theme.textTheme.titleSmall),
                  const SizedBox(height: AppSpace.s),
                  Wrap(
                    spacing: AppSpace.s,
                    runSpacing: AppSpace.s,
                    children: [
                      for (final h in NativeBridge.routerHosts)
                        ChoiceChip(
                          label: Text(h),
                          selected: _host == h,
                          onSelected: (_) => setState(() => _host = h),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.l),
                  TextField(
                    controller: _user,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Nama pengguna router',
                      hintText: 'admin',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                  const SizedBox(height: AppSpace.m),
                  TextField(
                    controller: _pass,
                    obscureText: _hide,
                    autocorrect: false,
                    enableSuggestions: false,
                    enabled: !_clearPassword,
                    decoration: InputDecoration(
                      labelText: 'Kata sandi router',
                      hintText: _hasPassword ? 'Tersimpan (kosongkan bila tidak diubah)' : 'Kata sandi login halaman router',
                      prefixIcon: const Icon(Icons.key_outlined),
                      suffixIcon: IconButton(
                        tooltip: _hide ? 'Tampilkan' : 'Sembunyikan',
                        icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                        onPressed: () => setState(() => _hide = !_hide),
                      ),
                    ),
                  ),
                  if (_hasPassword)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text('Hapus kata sandi tersimpan'),
                      value: _clearPassword,
                      onChanged: (v) => setState(() => _clearPassword = v ?? false),
                    ),
                  const SizedBox(height: AppSpace.s),
                  Text(
                    'Kata sandi disimpan terenkripsi di HP ini dan hanya dikirim ke alamat router di atas. '
                    'Sebagian router mengizinkan pengaturan tanpa login; bila router meminta login, isi di sini. '
                    'Kata sandi yang salah beberapa kali bisa mengunci login router sementara.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpace.l),
                  FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.check),
                    label: const Text('Simpan'),
                  ),
                ],
              ),
      ),
    );
  }
}
