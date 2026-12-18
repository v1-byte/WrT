import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/device_profile.dart';
import '../providers/app_state.dart';
import '../screens/device_profile_screen.dart';
import '../services/ip_guard.dart' show isPublicIp;
import 'motion.dart' show Reveal;
import 'profile_avatar.dart';

/// Profil custom siap dipakai: semua kolom valid DAN koordinat lokasi sudah
/// ditemukan. Hanya profil seperti ini yang boleh dipakai WRT Web / WRT Droid
/// (lokasi & IP custom wajib).
bool customProfileReady(DeviceProfile d) => d.isComplete && d.hasCoords;

/// Dialog "profil custom wajib" + tombol langsung ke Setting profil.
/// Dipakai WRT Web sebelum membuka situs dan WRT Droid sebelum membuka APK.
Future<void> showProfileRequired(
  BuildContext context, {
  required String title,
  required String body,
}) async {
  final open = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      icon: const Icon(Icons.shield_outlined),
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Batal'),
        ),
        FilledButton.tonal(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Buka Setting profil'),
        ),
      ],
    ),
  );
  if (open == true && context.mounted) {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const DeviceProfileScreen()),
    );
  }
}

/// Kartu identitas profil (hanya baca) untuk WRT Web dan WRT Droid.
/// Yang ditampilkan SELALU nilai custom dari Setting profil (nama HP, IP,
/// lokasi, software, proxy, DNS) — bukan nilai asli ponsel.
/// Ketuk untuk membuka Setting profil.
class ProfileSummary extends StatelessWidget {
  const ProfileSummary({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final d = state.deviceProfile;
    final p = state.activeProfile;
    final n = state.networkSetup;
    final proxy = state.proxies.where((e) => e.id == n.proxyId).firstOrNull;
    final ready = customProfileReady(d);

    final brand = d.spec?.brand ?? '';
    final title = d.name.trim().isEmpty ? 'Profil custom' : d.name.trim();
    final subtitle = [
      if (brand.isNotEmpty && !title.toLowerCase().startsWith(brand.toLowerCase()))
        brand,
      if (d.email.trim().isNotEmpty) d.email.trim(),
    ].join(' · ');

    final software = p == null
        ? 'Belum ada profil identitas aktif'
        : 'Android ${p.androidVersion} · ${p.platform}\n${p.language} · ${p.timezone}';
    final network =
        '${proxy == null ? 'Tanpa proxy' : proxy.label}\n'
        'DNS ${n.dnsServers.isEmpty ? 'belum diatur' : n.dnsServers.join(', ')}';

    final ipLocked = isPublicIp(d.ip);
    final coords = d.hasCoords
        ? '${d.lat!.toStringAsFixed(4)}, ${d.lng!.toStringAsFixed(4)}'
        : 'Koordinat belum ditemukan';

    final border = ready
        ? scheme.primary.withValues(alpha: 0.35)
        : scheme.outlineVariant;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: border),
      ),
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: ready
                ? [
                    scheme.primaryContainer.withValues(alpha: 0.85),
                    scheme.surfaceContainerLow,
                    scheme.tertiaryContainer.withValues(alpha: 0.55),
                  ]
                : [scheme.surfaceContainerLow, scheme.surfaceContainer],
          ),
        ),
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const DeviceProfileScreen()),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ---- Kepala: ikon beranimasi + nama + status ----
                Row(
                  children: [
                    ProfileAvatar(name: d.name, active: ready, size: 60),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (subtitle.isNotEmpty)
                            Text(
                              subtitle,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          const SizedBox(height: 6),
                          _StatusPill(ready: ready),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                  ],
                ),
                const SizedBox(height: 14),

                if (ready) ...[
                  // ---- Isi: IP & lokasi custom (wajib), software, jaringan ----
                  LayoutBuilder(builder: (context, c) {
                    final w = (c.maxWidth - 8) / 2;
                    final tiles = [
                      _InfoTile(
                        width: w,
                        icon: Icons.public,
                        label: 'IP CUSTOM',
                        value: d.ip,
                        note: ipLocked
                            ? 'Dikunci Penjaga IP'
                            : 'IP lokal: tidak bisa dikunci',
                        warn: !ipLocked,
                        tag: true,
                      ),
                      _InfoTile(
                        width: w,
                        icon: Icons.location_on_outlined,
                        label: 'LOKASI CUSTOM',
                        value: d.location,
                        note: coords,
                        tag: true,
                      ),
                      _InfoTile(
                        width: w,
                        icon: Icons.phone_android,
                        label: 'SOFTWARE',
                        value: software,
                      ),
                      _InfoTile(
                        width: w,
                        icon: Icons.lan_outlined,
                        label: 'JARINGAN',
                        value: network,
                      ),
                    ];
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < tiles.length; i++)
                          Reveal(index: i, child: tiles[i]),
                      ],
                    );
                  }),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(Icons.lock_outline, size: 14, color: scheme.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Situs dan aplikasi hanya diberi lokasi & IP custom ini.',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else
                  Text(
                    d.isComplete
                        ? 'Koordinat lokasi "${d.location}" belum ditemukan. '
                            'Buka Setting profil lalu simpan ulang lokasinya.'
                        : 'Lokasi & IP custom wajib diisi sebelum membuka situs '
                            'atau aplikasi. Ketuk untuk mengisi nama HP, IP, '
                            'lokasi, dan email.',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final bool ready;
  const _StatusPill({required this.ready});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = ready ? const Color(0xFF16A34A) : const Color(0xFFD97706);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(ready ? Icons.verified_user : Icons.warning_amber_rounded,
              size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            ready ? 'Identitas custom aktif' : 'Wajib dilengkapi',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Color.lerp(color, scheme.onSurface, 0.2),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  final double width;
  final IconData icon;
  final String label;
  final String value;
  final String? note;
  final bool warn;
  final bool tag;

  const _InfoTile({
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
    this.note,
    this.warn = false,
    this.tag = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: scheme.primary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    letterSpacing: 0.6,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (tag)
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (note != null) ...[
            const SizedBox(height: 2),
            Text(
              note!,
              style: theme.textTheme.labelSmall?.copyWith(
                color: warn ? const Color(0xFFD97706) : scheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}
