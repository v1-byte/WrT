import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/app_state.dart';
import '../services/native_bridge.dart';
import '../services/net_route.dart';
import '../services/prefs_keys.dart';
import '../services/updater.dart';
import '../theme/app_theme.dart';
import '../utils/app_version.dart';
import '../widgets/adaptive.dart';
import '../widgets/spring_switch.dart';

/// Pembaruan dari GitHub Releases (distribusi sideload).
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  final _repo = TextEditingController(text: kGithubRepo);
  bool _pre = false;
  bool _busy = false;
  String _status = '';
  double? _progress;
  ReleaseInfo? _release;
  String? _error;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        _repo.text = p.getString(PrefsKeys.updateRepo) ?? kGithubRepo;
        _pre = (p.getString(PrefsKeys.updateChannel) ?? 'stable') == 'pre';
      });
    });
  }

  @override
  void dispose() {
    _repo.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final app = context.read<AppState>();
    final repo = _repo.text.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(PrefsKeys.updateRepo, repo);
    await prefs.setString(PrefsKeys.updateChannel, _pre ? 'pre' : 'stable');
    setState(() {
      _busy = true;
      _error = null;
      _release = null;
      _status = 'Memeriksa rilis…';
    });
    try {
      final r = await checkForUpdate(
        app.routedFetcher,
        repo: repo,
        current: kAppVersion,
        includePre: _pre,
      );
      if (!mounted) return;
      setState(() {
        _release = r;
        _status = r == null ? 'Sudah versi terbaru ($kAppVersion).' : 'Tersedia ${r.tag}.';
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _install() async {
    final app = context.read<AppState>();
    final r = _release!;
    if (!await NativeBridge.canInstallApks()) {
      setState(() => _status = 'Izinkan WRT memasang aplikasi, lalu tekan Pasang lagi.');
      await NativeBridge.openInstallSettings();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _progress = 0;
      _status = 'Mengunduh ${r.assetName}…';
    });
    final client = RoutedHttpClient(app.resolveSmallRoute);
    try {
      final dir = Directory2.of(await getTemporaryDirectory());
      final f = await downloadAndVerify(r, dir, client, onProgress: (g, t) {
        if (mounted && t > 0) setState(() => _progress = g / t);
      });
      if (!mounted) return;
      setState(() => _status = 'SHA-256 cocok. Membuka pemasang sistem…');
      await NativeBridge.installApk(f.path);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      client.close();
      if (mounted) setState(() {
        _busy = false;
        _progress = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = _release;
    return Scaffold(
      appBar: AppBar(title: const Text('Pembaruan')),
      body: SafeArea(
        child: ContentWidth(
          child: ListView(
            padding: const EdgeInsets.all(AppSpace.m),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Versi terpasang: $kAppVersion', style: theme.textTheme.titleMedium),
                    const SizedBox(height: AppSpace.m),
                    TextField(
                      controller: _repo,
                      decoration: const InputDecoration(
                        labelText: 'Repositori GitHub (pemilik/nama)',
                        helperText: 'Rilis diambil dari GitHub Releases.',
                      ),
                    ),
                    SpringSwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Sertakan pra-rilis'),
                      value: _pre,
                      onChanged: (v) => setState(() => _pre = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.m),
              FilledButton.icon(
                onPressed: _busy ? null : _check,
                icon: const Icon(Icons.system_update_alt),
                label: const Text('Periksa pembaruan'),
              ),
              if (_busy && _progress == null) const Padding(
                padding: EdgeInsets.only(top: AppSpace.m),
                child: LinearProgressIndicator(),
              ),
              if (_progress != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.m),
                  child: LinearProgressIndicator(value: _progress),
                ),
              if (_status.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.m),
                  child: Semantics(liveRegion: true, child: Text(_status)),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.s),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ),
                ),
              if (r != null) ...[
                const SizedBox(height: AppSpace.m),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${r.name}${r.prerelease ? ' (pra-rilis)' : ''}', style: theme.textTheme.titleMedium),
                      const SizedBox(height: AppSpace.xs),
                      Text('${r.assetName} · ${(r.size / (1024 * 1024)).toStringAsFixed(1)} MB'),
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        r.sha256 == null
                            ? 'SHA-256 tidak tersedia: pemasangan diblokir.'
                            : 'SHA-256: ${r.sha256!.substring(0, 16)}…',
                        style: TextStyle(color: r.sha256 == null ? theme.colorScheme.error : null),
                      ),
                      if (r.notes.isNotEmpty) ...[
                        const SizedBox(height: AppSpace.s),
                        Text(r.notes, maxLines: 12, overflow: TextOverflow.ellipsis),
                      ],
                      const SizedBox(height: AppSpace.m),
                      FilledButton.icon(
                        onPressed: (_busy || r.sha256 == null) ? null : _install,
                        icon: const Icon(Icons.download),
                        label: const Text('Unduh, verifikasi, dan pasang'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpace.m),
              Text(
                'APK hanya dipasang bila SHA-256 cocok. Android menolak APK yang '
                'tanda tangannya berbeda dari app terpasang, jadi rilis harus '
                'ditandatangani dengan kunci yang sama.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Folder khusus unduhan di dalam cache (dicakup FileProvider `cache-path`).
class Directory2 {
  static Directory of(Directory cache) => Directory('${cache.path}/updates');
}
