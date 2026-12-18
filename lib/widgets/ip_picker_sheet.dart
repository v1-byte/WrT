import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/ip_guard.dart' show isPublicIp, measureDeviceExitIp;
import '../services/ip_options.dart';
import '../services/proxy_catalog.dart';

/// Lembar "Pilih IP" untuk kolom IP perangkat. Tiga sumber:
/// 1. IP keluar ponsel sekarang (diukur saat diminta; lewat VPN bila aktif),
/// 2. IP dari Manajer Proxy (teruji = pasti, belum dites = perkiraan),
/// 3. IP yang pernah disimpan.
/// Mengembalikan [IpOption] terpilih, atau null bila ditutup.
Future<IpOption?> showIpPickerSheet(BuildContext context, {String current = ''}) {
  return showModalBottomSheet<IpOption>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _IpPickerSheet(current: current.trim()),
  );
}

class _IpPickerSheet extends StatefulWidget {
  final String current;
  const _IpPickerSheet({required this.current});

  @override
  State<_IpPickerSheet> createState() => _IpPickerSheetState();
}

class _IpPickerSheetState extends State<_IpPickerSheet> {
  bool _measuring = false;
  IpOption? _exit;
  String? _exitError;

  Future<void> _measure() async {
    setState(() {
      _measuring = true;
      _exitError = null;
    });
    final r = await measureDeviceExitIp();
    if (!mounted) return;
    setState(() {
      _measuring = false;
      if (r.ok) {
        final country = (r.country ?? '').trim().toUpperCase();
        _exit = IpOption(
          ip: r.ip!.trim(),
          title: r.ip!.trim(),
          subtitle: [
            'IP yang dilihat aplikasi sekarang',
            if (country.isNotEmpty) country,
          ].join(' · '),
          source: IpSource.deviceExit,
          verified: true,
        );
      } else {
        _exitError = r.error ?? 'IP keluar tidak bisa diukur';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final proxyOpts =
        proxyIpOptions(ProxyCatalog.sorted(app.proxies, app.activeLocation));
    final history = app.ipHistory;

    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Text(
            text,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.primary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        );

    Widget tile(IpOption o, {Widget? trailing}) {
      final selected = o.ip == widget.current;
      final public = isPublicIp(o.ip);
      return ListTile(
        leading: Icon(
          switch (o.source) {
            IpSource.deviceExit => Icons.wifi_tethering,
            IpSource.proxy => o.verified ? Icons.verified_outlined : Icons.dns_outlined,
            IpSource.history => Icons.history,
          },
          color: o.verified ? scheme.primary : scheme.onSurfaceVariant,
        ),
        title: Text(o.title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          public ? o.subtitle : '${o.subtitle} · IP lokal, tidak dikunci',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: trailing ??
            (selected ? Icon(Icons.check_circle, color: scheme.primary) : null),
        selected: selected,
        onTap: () => Navigator.pop(context, o),
      );
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text('Pilih IP',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              subtitle: Text(
                'IP publik dipakai sebagai kunci: situs/aplikasi hanya dibuka '
                'bila IP keluarnya sama. Pilih IP yang jalurnya memang Anda pakai.',
              ),
            ),

            // 1. IP keluar ponsel sekarang
            header('IP KELUAR SEKARANG'),
            if (_exit != null)
              tile(_exit!)
            else
              ListTile(
                leading: _measuring
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : const Icon(Icons.speed),
                title: Text(_measuring ? 'Mengukur…' : 'Ukur IP keluar ponsel'),
                subtitle: Text(_exitError ??
                    'Bila VPN/proxy sistem aktif, ini IP-nya. Pasti lolos kunci IP.'),
                onTap: _measuring ? null : _measure,
              ),

            // 2. Dari Manajer Proxy
            header('DARI PROXY (${proxyOpts.length})'),
            if (proxyOpts.isEmpty)
              const ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('Belum ada proxy'),
                subtitle: Text(
                    'Tambah dan tes proxy di "Atur IP, proxy dan DNS" agar IP keluarnya muncul di sini.'),
              )
            else
              for (final o in proxyOpts) tile(o),

            // 3. Riwayat
            if (history.isNotEmpty) ...[
              header('TERAKHIR DIPAKAI'),
              for (final ip in history)
                tile(
                  IpOption(
                    ip: ip,
                    title: ip,
                    subtitle: 'Pernah disimpan di profil',
                    source: IpSource.history,
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Hapus dari riwayat',
                    onPressed: () => app.removeIpHistory(ip),
                  ),
                ),
            ],
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
