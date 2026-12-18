import 'dart:math' as math;
import 'package:flutter/material.dart';

/// True bila pengguna mematikan animasi di pengaturan aksesibilitas
/// ("Hapus animasi"). Semua animasi di file ini patuh pada ini.
bool motionReduced(BuildContext c) =>
    MediaQuery.maybeOf(c)?.disableAnimations ?? false;

/// Muncul dengan fade + geser naik. [index] membuat item berurutan (stagger)
/// tanpa Timer: jeda dihitung di dalam satu controller.
class Reveal extends StatefulWidget {
  final Widget child;
  final int index;
  final Offset offset;
  final Duration duration;

  const Reveal({
    super.key,
    required this.child,
    this.index = 0,
    this.offset = const Offset(0, 0.06),
    this.duration = const Duration(milliseconds: 380),
  });

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  static const _step = 55; // ms antar item
  late final int _delayMs = math.min(widget.index, 10) * _step;
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _delayMs + widget.duration.inMilliseconds),
  );
  late final Animation<double> _a = CurvedAnimation(
    parent: _c,
    curve: Interval(
      _delayMs / (_delayMs + widget.duration.inMilliseconds),
      1,
      curve: Curves.easeOutCubic,
    ),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (motionReduced(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _a,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _a.value,
        child: FractionalTranslation(
          translation: Offset(
            widget.offset.dx * (1 - _a.value),
            widget.offset.dy * (1 - _a.value),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Mengecil sedikit saat ditekan, memantul kembali saat dilepas. Memakai
/// Listener, jadi tidak mencuri ketukan dari tombol di dalamnya.
class Pressable extends StatefulWidget {
  final Widget child;
  final double scale;
  const Pressable({super.key, required this.child, this.scale = 0.96});

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = motionReduced(context);
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: (_down && !reduced) ? widget.scale : 1,
        duration: Duration(milliseconds: reduced ? 0 : 120),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

/// Lingkaran berdenyut (mis. penanda "sedang merekam"). Hanya beranimasi
/// selama [active]; berhenti total (tanpa controller berjalan) saat tidak.
class PulseDot extends StatefulWidget {
  final bool active;
  final Color color;
  final double size;
  const PulseDot({
    super.key,
    required this.active,
    this.color = Colors.red,
    this.size = 10,
  });

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  void _sync() {
    final run = widget.active && !motionReduced(context);
    if (run && !_c.isAnimating) {
      _c.repeat();
    } else if (!run && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PulseDot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s * 2.4,
      height: s * 2.4,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              if (widget.active)
                Container(
                  width: s + s * 1.4 * t,
                  height: s + s * 1.4 * t,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color.withValues(alpha: 0.35 * (1 - t)),
                  ),
                ),
              Container(
                width: s,
                height: s,
                decoration:
                    BoxDecoration(shape: BoxShape.circle, color: widget.color),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Transisi halaman: fade + geser naik halus, dengan halaman lama sedikit
/// bergeser ke atas. Dipakai lewat PageTransitionsTheme di app_theme.dart.
class FadeSlideTransitionsBuilder extends PageTransitionsBuilder {
  const FadeSlideTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (motionReduced(context)) return child;
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    final out = CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeInCubic);
    return FadeTransition(
      opacity: Tween<double>(begin: 0, end: 1).animate(curved),
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero)
            .animate(curved),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1).animate(curved),
          // Halaman yang tertutup mundur sedikit (mengecil dan meredup).
          child: ScaleTransition(
            scale: Tween<double>(begin: 1, end: 0.97).animate(out),
            child: FadeTransition(
              opacity: Tween<double>(begin: 1, end: 0.6).animate(out),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
