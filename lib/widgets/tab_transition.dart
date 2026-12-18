import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'motion.dart';

/// Pengganti IndexedStack dengan transisi sumbu bersama: halaman baru geser
/// masuk sambil memudar, halaman lama geser keluar ke arah berlawanan, dan
/// sapuan blur kaca sekilas di tengah perpindahan.
///
/// Semua anak tetap hidup (state tidak hilang), sama seperti IndexedStack.
/// Anak yang tidak terlihat dimatikan: tidak digambar, tidak menerima sentuhan,
/// dan tickernya berhenti (TickerMode). Dengan "Hapus animasi", pindah langsung.
class AnimatedIndexedStack extends StatefulWidget {
  final int index;
  final List<Widget> children;
  final Duration duration;

  /// Geser horizontal sebagai pecahan lebar.
  final double shift;

  /// Blur maksimum (sigma) di tengah transisi. 0 = tanpa blur.
  final double blur;

  const AnimatedIndexedStack({
    super.key,
    required this.index,
    required this.children,
    this.duration = const Duration(milliseconds: 340),
    this.shift = 0.08,
    this.blur = 4,
  });

  @override
  State<AnimatedIndexedStack> createState() => _AnimatedIndexedStackState();
}

class _AnimatedIndexedStackState extends State<AnimatedIndexedStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1, // diam
  );
  late int _from = widget.index;

  @override
  void didUpdateWidget(AnimatedIndexedStack old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    _from = old.index;
    if (motionReduced(context)) {
      _c.value = 1;
    } else {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeOutCubic.transform(_c.value);
          final moving = _c.value < 1;
          final dir = widget.index >= _from ? 1.0 : -1.0;
          return Stack(
            children: [
              for (var i = 0; i < widget.children.length; i++)
                _slot(
                  i,
                  active: i == widget.index,
                  leaving: moving && i == _from && i != widget.index,
                  t: t,
                  dir: dir,
                ),
              // Sapuan kaca: hanya ada selama transisi (sibling terakhir, jadi
              // tidak mengganggu state anak).
              if (moving && widget.blur > 0)
                Positioned.fill(
                  child: IgnorePointer(
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(
                        sigmaX: glassSigma(_c.value, widget.blur),
                        sigmaY: glassSigma(_c.value, widget.blur),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _slot(int i,
      {required bool active,
      required bool leaving,
      required double t,
      required double dir}) {
    final visible = active || leaving;
    final double opacity;
    final double dx;
    if (leaving) {
      opacity = 1 - t;
      dx = -dir * widget.shift * t;
    } else {
      // Aktif: sedang masuk (t < 1) atau sudah diam (t == 1).
      opacity = t;
      dx = dir * widget.shift * (1 - t);
    }
    return TickerMode(
      key: ValueKey<int>(i),
      enabled: visible,
      child: Offstage(
        offstage: !visible,
        child: IgnorePointer(
          ignoring: !active,
          child: Opacity(
            opacity: opacity.clamp(0.0, 1.0).toDouble(),
            child: FractionalTranslation(
              translation: Offset(dx, 0),
              child: widget.children[i],
            ),
          ),
        ),
      ),
    );
  }
}

/// Sigma blur kaca pada kemajuan [p] (0..1): hampir 0 di ujung, puncak di
/// tengah. Murni supaya bisa dites. Hasil selalu > 0 (filter blur tidak boleh 0).
double glassSigma(double p, double max) {
  final s = max * math.sin(p.clamp(0.0, 1.0) * math.pi);
  return s < 0.01 ? 0.01 : s;
}
