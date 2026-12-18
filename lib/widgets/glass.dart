import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// Panel kaca: latar buram tembus pandang dengan garis tepi tipis dan kilau
/// halus di sudut. Dipakai di atas isi yang bergerak (peta, WebView, gambar),
/// karena efek burammnya baru terlihat bila ada sesuatu di belakangnya.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double blur;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 20,
    this.blur = 18,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final shape = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Material(
          type: MaterialType.transparency,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: shape,
              border: Border.all(
                color: dark
                    ? Colors.white.withValues(alpha: 0.16)
                    : Colors.white.withValues(alpha: 0.85),
              ),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: dark
                    ? [
                        Colors.white.withValues(alpha: 0.12),
                        scheme.secondary.withValues(alpha: 0.05),
                      ]
                    : [
                        Colors.white.withValues(alpha: 0.82),
                        scheme.primary.withValues(alpha: 0.06),
                      ],
              ),
            ),
            child: InkWell(
              borderRadius: shape,
              onTap: onTap,
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Latar berpendar oranye dan cyan di atas hitam (gelap) atau putih (terang).
/// Pasang di belakang konten dengan Stack, mis. di layar yang punya banyak
/// [GlassCard]. Tidak dipasang ke seluruh aplikasi supaya perpindahan halaman
/// tidak menampakkan halaman di bawahnya.
class GlassBackdrop extends StatelessWidget {
  final Widget child;
  const GlassBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-0.9, -0.9),
              radius: 1.1,
              colors: [
                scheme.primary.withValues(alpha: dark ? 0.30 : 0.22),
                Colors.transparent,
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.95, 0.9),
              radius: 1.0,
              colors: [
                scheme.secondary.withValues(alpha: dark ? 0.26 : 0.18),
                Colors.transparent,
              ],
            ),
          ),
        ),
        child,
      ],
    );
  }
}
