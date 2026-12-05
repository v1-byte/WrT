import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Lembar "Cara pakai": tiga langkah bergambar angka, sesuai mode yang sedang
/// terbuka. [onOpenFeatures] dipanggil setelah lembar ditutup.
Future<void> showHelpSheet(
  BuildContext context, {
  required bool webMode,
  required VoidCallback onOpenFeatures,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => _HelpSheet(
      webMode: webMode,
      onOpenFeatures: () {
        Navigator.pop(ctx);
        onOpenFeatures();
      },
      onClose: () => Navigator.pop(ctx),
    ),
  );
}

class _HelpSheet extends StatelessWidget {
  final bool webMode;
  final VoidCallback onOpenFeatures;
  final VoidCallback onClose;

  const _HelpSheet({
    required this.webMode,
    required this.onOpenFeatures,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final steps = webMode
        ? const [
            ('Salin alamat situs',
                'Buka situs di Chrome, ketuk kolom alamatnya, lalu pilih Salin.'),
            ('Tempel di WRT',
                'Kembali ke sini, lalu tekan tombol "Tempel dari salinan".'),
            ('Tekan "Buka situs"',
                'Situs terbuka di jendela WRT memakai profil yang aktif.'),
          ]
        : const [
            ('Pilih aplikasi',
                'Cari aplikasi di daftar, lalu ketuk gambarnya untuk membukanya. '
                    'Tahan lama untuk pilihan lain (favorit, salin nama).'),
            ('Nyalakan "Panel status"',
                'Panel kecil akan melayang di atas aplikasi, supaya Anda tahu '
                    'WRT sedang aktif.'),
            ('Atur lokasi (boleh dilewati)',
                'Tekan "Lokasi tiruan", pilih tempat di peta, lalu '
                    '"Gunakan lokasi ini".'),
          ];

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.m,
          0,
          AppSpace.m,
          AppSpace.m,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                webMode ? 'Cara memakai WRT Web' : 'Cara memakai WRT Droid',
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              'Cukup tiga langkah.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpace.m),
            for (var i = 0; i < steps.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.m),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: theme.colorScheme.primary,
                      foregroundColor: theme.colorScheme.onPrimary,
                      child: Text('${i + 1}'),
                    ),
                    const SizedBox(width: AppSpace.m),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            steps[i].$1,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(steps[i].$2),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            Text(
              'Ingin tahu fitur lain? Tekan tombol di bawah, atau ikon kotak-kotak '
              'di pojok kanan atas.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpace.m),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onOpenFeatures,
                icon: const Icon(Icons.apps),
                label: const Text('Lihat semua fitur'),
              ),
            ),
            const SizedBox(height: AppSpace.s),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onClose,
                child: const Text('Mengerti'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
