import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive.dart';
import 'apk_screen.dart';
import 'audit_screen.dart';
import 'device_profile_screen.dart';
import 'history_screen.dart';
import 'leak_score_screen.dart';
import 'location_screen.dart';
import 'network_setup_screen.dart';
import 'proxy_manager_screen.dart';
import 'readiness_screen.dart';
import 'scenario_screen.dart';
import 'session_history_screen.dart';
import 'settings_screen.dart';

/// Pengganti menu ⋮ yang tersembunyi: semua fitur ditampilkan sebagai daftar
/// tombol besar, dikelompokkan, dengan satu kalimat penjelasan bahasa sehari-hari.
class FeaturesScreen extends StatelessWidget {
  const FeaturesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final groups = <_Group>[
      _Group('Mulai di sini', [
        _Feature(
          icon: Icons.radar,
          title: 'Cek keamanan',
          desc: 'Satu ketukan untuk memeriksa apakah IP, lokasi, dan zona waktu '
              'Anda bocor (skor kebocoran). Hasilnya nilai A sampai E beserta saran.',
          page: () => const LeakScoreScreen(),
        ),
        _Feature(
          icon: Icons.checklist_rtl,
          title: 'Persiapan ponsel',
          desc: 'Daftar langkah awal (izin dan pengaturan) agar lokasi tiruan '
              'berjalan lancar.',
          page: () => const ReadinessScreen(),
        ),
      ]),
      _Group('Analisis', [
        _Feature(
          icon: Icons.android,
          title: 'Baca APK',
          desc: 'Lihat izin, sertifikat, komponen terbuka, dan URL (hanya-baca).',
          page: () => const ApkScreen(),
        ),
      ]),
      _Group('Identitas dan jaringan', [
        _Feature(
          icon: Icons.badge_outlined,
          title: 'Setting profil',
          desc: 'Atur nama perangkat, IP, dan lokasi yang akan dilihat situs.',
          page: () => const DeviceProfileScreen(),
        ),
        _Feature(
          icon: Icons.bolt_outlined,
          title: 'Skenario',
          desc: 'Paket pengaturan (lokasi, bahasa, proxy) yang bisa dipakai '
              'dengan satu ketukan.',
          page: () => const ScenarioScreen(),
        ),
        _Feature(
          icon: Icons.vpn_lock,
          title: 'Setting jaringan',
          desc: 'Pilih IP keluar (proxy) dan DNS publik, dengan atau tanpa '
              'VPN lokal.',
          page: () => const NetworkSetupScreen(),
        ),
        _Feature(
          icon: Icons.dns_outlined,
          title: 'Daftar proxy',
          desc: 'Proxy adalah jalur internet perantara. Di sini Anda menambah, '
              'mengetes, dan mengurutkannya.',
          page: () => const ProxyManagerScreen(),
        ),
      ]),
      _Group('Lokasi', [
        _Feature(
          icon: Icons.my_location_outlined,
          title: 'Lokasi tiruan',
          desc: 'Pilih tempat di peta lalu pakai sebagai lokasi Anda. Kembali '
              'ke lokasi asli kapan saja.',
          page: () => const LocationScreen(),
        ),
      ]),
      _Group('Riwayat dan pemeriksaan', [
        _Feature(
          icon: Icons.history,
          title: 'Riwayat situs',
          desc: 'Ketuk satu situs untuk membukanya lagi. Beri bintang untuk '
              'favorit.',
          page: () => const HistoryScreen(),
        ),
        _Feature(
          icon: Icons.timeline,
          title: 'Riwayat sesi',
          desc: 'Ringkasan tiap sesi yang pernah dijalankan. Disimpan hanya di '
              'ponsel ini.',
          page: () => const SessionHistoryScreen(),
        ),
        _Feature(
          icon: Icons.security_outlined,
          title: 'Uji privasi',
          desc: 'Buka situs pengecek pihak ketiga dengan profil aktif untuk '
              'melihat apa yang terbaca tentang Anda.',
          page: () => const AuditScreen(),
        ),
      ]),
      _Group('Lainnya', [
        _Feature(
          icon: Icons.settings_outlined,
          title: 'Pengaturan',
          desc: 'Tema, kunci aplikasi, pembaruan, dan pilihan lainnya.',
          page: () => const SettingsScreen(),
        ),
      ]),
    ];

    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Semua fitur')),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: AppSpace.xl),
          children: [
            for (final g in groups) ...[
              SectionTitle(g.title),
              for (final f in g.items)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.m,
                    0,
                    AppSpace.m,
                    AppSpace.s,
                  ),
                  child: AppCard(
                    index: g.items.indexOf(f),
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.m,
                        vertical: AppSpace.xs,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.card),
                      ),
                      leading: CircleAvatar(
                        backgroundColor: theme.colorScheme.primaryContainer,
                        foregroundColor: theme.colorScheme.onPrimaryContainer,
                        child: Icon(f.icon),
                      ),
                      title: Text(
                        f.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: AppSpace.xs),
                        child: Text(f.desc),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => f.page()),
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Group {
  final String title;
  final List<_Feature> items;
  const _Group(this.title, this.items);
}

class _Feature {
  final IconData icon;
  final String title;
  final String desc;
  final Widget Function() page;
  const _Feature({
    required this.icon,
    required this.title,
    required this.desc,
    required this.page,
  });
}
