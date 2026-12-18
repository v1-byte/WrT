
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class OnboardingScreen extends StatefulWidget {
  final VoidCallback onDone;
  const OnboardingScreen({super.key, required this.onDone});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _page = PageController();
  int _index = 0;
  final _pages = const [
    _PageData(
      icon: Icons.shield_outlined,
      title: 'Wireless Rooted Tool',
      body: 'Satu aplikasi dengan dua bagian:\n\n• WRT Web — membuka situs web dengan profil Anda\n• WRT Droid — membuka aplikasi lain di ponsel, dengan panel status dan lokasi tiruan\n\nPindah bagian lewat tombol di bawah layar. Butuh bantuan? Tekan ikon tanda tanya di pojok kanan atas.',
    ),
    _PageData(
      icon: Icons.language,
      title: 'WRT Web',
      body: '1. Salin alamat situs (misalnya dari Chrome)\n2. Tekan "Tempel dari salinan"\n3. Tekan "Buka situs"\n\nPerlindungan profil hanya berlaku di jendela web milik WRT.',
    ),
    _PageData(
      icon: Icons.android,
      title: 'WRT Droid',
      body: '1. Cari aplikasi di daftar\n2. Ketuk gambarnya untuk membukanya\n3. Nyalakan "Panel status" dan/atau "Lokasi tiruan" bila perlu\n\nProfil Web tidak ikut berlaku di aplikasi lain.',
    ),
    _PageData(
      icon: Icons.warning_amber_outlined,
      title: 'Batas privasi',
      body: '• Bukan VPN untuk seluruh ponsel\n• Tidak mengubah nomor identitas perangkat (Android ID / IMEI)\n• Lokasi tiruan perlu diizinkan dulu di Opsi pengembang (ada panduannya di Persiapan ponsel)\n• Gunakan dengan bijak',
    ),
  ];

  Future<void> _finish() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('wrt_onboarding_done', true);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: _finish, child: const Text('Lewati panduan')),
            ),
            Expanded(
              child: PageView.builder(
                controller: _page,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) {
                  final p = _pages[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        i == 0
                            ? Image.asset(
                                'assets/wrt_logo.png',
                                width: 180,
                                color: theme.colorScheme.onSurface,
                                colorBlendMode: BlendMode.srcIn,
                               filterQuality: FilterQuality.high,
)
                            : Icon(p.icon, size: 72, color: theme.colorScheme.primary),
                        const SizedBox(height: 28),
                        Text(p.title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        Text(p.body, style: theme.textTheme.bodyLarge?.copyWith(height: 1.45, color: theme.colorScheme.onSurfaceVariant), textAlign: TextAlign.center),
                      ],
                    ),
                  );
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                _pages.length,
                (i) => Container(
                  width: 8, height: 8,
                  margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i == _index ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: () {
                    if (_index < _pages.length - 1) {
                      _page.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
                    } else {
                      _finish();
                    }
                  },
                  child: Text(_index < _pages.length - 1 ? 'Lanjut' : 'Mulai pakai WRT'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PageData {
  final IconData icon;
  final String title;
  final String body;
  const _PageData({required this.icon, required this.title, required this.body});
}
