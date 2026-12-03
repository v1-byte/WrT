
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
      body: 'Satu APK dengan dua fitur:\n\n• WRT Web — tempel URL, jalankan di WebView WRT\n• WRT Droid — daftar APK terinstal, jalankan app\n\nPilih mode di bilah bawah.',
    ),
    _PageData(
      icon: Icons.language,
      title: 'WRT Web',
      body: '1. Tempel URL (misalnya dari Chrome)\n2. Pilih profil identitas\n3. Tekan Cari / Jalankan\n\nSistem fingerprint, WebRTC, proxy profil berlaku di WebView WRT saja.',
    ),
    _PageData(
      icon: Icons.android,
      title: 'WRT Droid',
      body: '1. Lihat kolom APK yang sudah terinstal\n2. Ketuk untuk menjalankan APK\n3. Aktifkan Overlay dan/atau Mock location\n\nProfil Web tidak menempel ke APK lain.',
    ),
    _PageData(
      icon: Icons.warning_amber_outlined,
      title: 'Batas privasi',
      body: '• Bukan VPN sistem\n• Tidak mengubah Android ID / IMEI\n• Mock location perlu aplikasi lokasi tiruan di Opsi pengembang\n• Gunakan secara bertanggung jawab',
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
              child: TextButton(onPressed: _finish, child: const Text('Lewati')),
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
                height: 48,
                child: FilledButton(
                  onPressed: () {
                    if (_index < _pages.length - 1) {
                      _page.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
                    } else {
                      _finish();
                    }
                  },
                  child: Text(_index < _pages.length - 1 ? 'Lanjut' : 'Mulai'),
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
