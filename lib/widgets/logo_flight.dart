import 'package:flutter/material.dart';
import 'motion.dart';

/// Koordinator "logo terbang": logo splash mengecil dan meluncur ke ikon di
/// banner layar utama. Bukan Hero (splash dan layar utama bukan dua rute),
/// jadi posisi tujuan dicari lewat pendaftaran [LogoFlightTarget].
class LogoFlight {
  LogoFlight._();

  /// null = tidak ada penerbangan (ikon target tampil normal).
  /// 0..1 = sedang terbang; ikon target tersembunyi sampai logo mendarat.
  static final ValueNotifier<double?> progress = ValueNotifier<double?>(null);

  static BuildContext? _target;

  static void register(BuildContext c) => _target = c;

  static void unregister(BuildContext c) {
    if (identical(_target, c)) _target = null;
  }

  /// Kotak tujuan di koordinat layar, atau null bila belum ada target.
  static Rect? targetRect() {
    final c = _target;
    if (c == null || !c.mounted) return null;
    final ro = c.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
    return ro.localToGlobal(Offset.zero) & ro.size;
  }
}

/// Opasitas ikon tujuan selama penerbangan: tersembunyi sampai 70%, lalu
/// muncul sementara logo memudar. Murni supaya bisa dites.
double flightTargetOpacity(double? progress) {
  if (progress == null) return 1;
  return ((progress - 0.7) / 0.3).clamp(0.0, 1.0).toDouble();
}

/// Opasitas logo terbang: penuh sampai 75%, lalu memudar saat mendarat.
double flightLogoOpacity(double t) =>
    t <= 0.75 ? 1.0 : (1 - (t - 0.75) / 0.25).clamp(0.0, 1.0).toDouble();

/// Bungkus ikon banner yang menjadi tujuan penerbangan logo. Hanya tab yang
/// terlihat (TickerMode aktif) yang mendaftar, supaya banner di tab lain tidak
/// jadi tujuan.
class LogoFlightTarget extends StatefulWidget {
  final Widget child;
  const LogoFlightTarget({super.key, required this.child});

  @override
  State<LogoFlightTarget> createState() => _LogoFlightTargetState();
}

class _LogoFlightTargetState extends State<LogoFlightTarget> {
  @override
  void dispose() {
    LogoFlight.unregister(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (TickerMode.of(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && TickerMode.of(context)) LogoFlight.register(context);
      });
    }
    return ValueListenableBuilder<double?>(
      valueListenable: LogoFlight.progress,
      child: widget.child,
      builder: (context, p, child) =>
          Opacity(opacity: flightTargetOpacity(p), child: child),
    );
  }
}

/// Logo yang terbang dari [from] ke ikon tujuan. Dipasang di atas layar utama
/// oleh `_Root`; memanggil [onDone] setelah mendarat.
class LogoFlightOverlay extends StatefulWidget {
  final Rect from;
  final String asset;
  final VoidCallback onDone;

  const LogoFlightOverlay({
    super.key,
    required this.from,
    required this.onDone,
    this.asset = 'assets/wrt_logo.png',
  });

  @override
  State<LogoFlightOverlay> createState() => _LogoFlightOverlayState();
}

class _LogoFlightOverlayState extends State<LogoFlightOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );
  Rect? _lastTarget;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    LogoFlight.progress.value = 0;
    _c.addListener(() {
      LogoFlight.progress.value = Curves.easeInOutCubic.transform(_c.value);
    });
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) widget.onDone();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (motionReduced(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onDone();
      });
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    // Jangan ubah notifier saat pohon sedang dibongkar.
    WidgetsBinding.instance
        .addPostFrameCallback((_) => LogoFlight.progress.value = null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final target = LogoFlight.targetRect() ?? _lastTarget;
          if (target != null) _lastTarget = target;
          final e = Curves.easeInOutCubic.transform(_c.value);
          final Rect rect;
          final double opacity;
          if (target == null) {
            // Tidak ada tujuan (mis. tab Droid): mengecil sedikit lalu memudar.
            rect = Rect.lerp(
                widget.from, widget.from.deflate(widget.from.width * 0.12), e)!;
            opacity = 1 - e;
          } else {
            rect = Rect.lerp(widget.from, target, e)!;
            opacity = flightLogoOpacity(_c.value);
          }
          return Stack(
            children: [
              Positioned.fromRect(
                rect: rect,
                child: Opacity(
                  opacity: opacity,
                  child: Image.asset(
                    widget.asset,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.high,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
