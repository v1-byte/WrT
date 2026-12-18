import 'package:flutter/material.dart';
import 'motion.dart';

/// Sapuan kilau yang bergeser di atas [child] (biasanya kotak-kotak
/// kerangka). Satu controller untuk seluruh daftar, jadi murah di ponsel
/// lemah. Berhenti otomatis saat tab tidak terlihat (TickerMode), dan diam
/// total bila "Hapus animasi" aktif.
class Shimmer extends StatefulWidget {
  final Widget child;
  final Duration period;

  const Shimmer({
    super.key,
    required this.child,
    this.period = const Duration(milliseconds: 1500),
  });

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: widget.period);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = motionReduced(context);
    if (reduced) {
      _c.stop();
      _started = false;
    } else if (!_started) {
      _started = true;
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (motionReduced(context)) return widget.child;
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.onSurface.withValues(alpha: 0.0);
    final glow = scheme.onSurface.withValues(alpha: 0.14);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) {
          return ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (rect) => LinearGradient(
              colors: [base, glow, base],
              stops: const [0.35, 0.5, 0.65],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              transform: _SlideTransform(_c.value),
            ).createShader(rect),
            child: child,
          );
        },
      ),
    );
  }
}

/// Menggeser gradien dari kiri ke kanan seluas 3x lebar (mulai di luar kiri,
/// selesai di luar kanan) sesuai [t] 0..1.
class _SlideTransform extends GradientTransform {
  final double t;
  const _SlideTransform(this.t);

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    return Matrix4.translationValues(bounds.width * (t * 3 - 1.5), 0, 0);
  }
}

/// Kerangka grid aplikasi Droid (3 kolom) selagi daftar dimuat. Bentuknya
/// meniru [AppTile]: kotak kaca, ikon bulat, dua garis nama.
class AppGridSkeleton extends StatelessWidget {
  final double mainAxisExtent;
  final int count;
  final EdgeInsetsGeometry padding;

  const AppGridSkeleton({
    super.key,
    required this.mainAxisExtent,
    this.count = 15,
    this.padding = const EdgeInsets.fromLTRB(12, 0, 12, 150),
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tile = scheme.surfaceContainerHighest.withValues(alpha: 0.45);
    final bar = scheme.onSurface.withValues(alpha: 0.12);
    return Semantics(
      label: 'Memuat daftar aplikasi',
      child: ExcludeSemantics(
        child: Shimmer(
          child: GridView.builder(
            padding: padding,
            // Tetap bisa ditarik untuk muat ulang (RefreshIndicator).
            physics: const AlwaysScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: mainAxisExtent,
            ),
            itemCount: count,
            itemBuilder: (context, i) => DecoratedBox(
              decoration: BoxDecoration(
                color: tile,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: bar,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const SizedBox(width: 44, height: 44),
                    ),
                    const SizedBox(height: 10),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: bar,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const SizedBox(width: 56, height: 8),
                    ),
                    const SizedBox(height: 6),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: bar,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const SizedBox(width: 36, height: 8),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
