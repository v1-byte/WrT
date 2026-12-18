import 'brand_images.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../services/copilot_service.dart';
import 'motion.dart';

enum CopilotIconActivity { ready, thinking, done, error }

CopilotIconActivity copilotIconActivity(CopilotChat chat) {
  if (chat.busy) return CopilotIconActivity.thinking;
  if (chat.error != null) return CopilotIconActivity.error;
  if (chat.messages.any((m) => m.role == 'assistant' && m.text.isNotEmpty)) {
    return CopilotIconActivity.done;
  }
  return CopilotIconActivity.ready;
}

String copilotIconActivityLabel(CopilotIconActivity activity) =>
    switch (activity) {
      CopilotIconActivity.ready => 'Siap',
      CopilotIconActivity.thinking => 'Sedang berpikir…',
      CopilotIconActivity.done => 'Selesai',
      CopilotIconActivity.error => 'Ada kendala',
    };

/// Gradien merek untuk ikon: warna utama -> warna tersier tema.
/// [active] false = abu-abu netral (ikon nonaktif).
LinearGradient proGradient(BuildContext context, {bool active = true}) {
  final s = Theme.of(context).colorScheme;
  if (!active) {
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [s.onSurfaceVariant, s.onSurfaceVariant],
    );
  }
  // Tiga titik warna: sorotan terang di kiri atas, lalu warna utama, lalu
  // tersier. Memberi kesan kedalaman (kilap) seperti ikon iOS, bukan rata.
  final highlight = Color.lerp(s.primary, Colors.white, 0.30)!;
  return LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [highlight, s.primary, s.tertiary],
    stops: const [0.0, 0.42, 1.0],
  );
}

/// Ikon Material berwarna gradien (bukan warna rata).
class GradientIcon extends StatelessWidget {
  final IconData icon;
  final double size;
  final bool active;
  final String? semanticLabel;

  const GradientIcon(
    this.icon, {
    super.key,
    this.size = 24,
    this.active = true,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final g = proGradient(context, active: active);
    final glow = Theme.of(context).colorScheme.primary;
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (r) => g.createShader(r),
      child: Icon(
        icon,
        size: size,
        color: Colors.white,
        semanticLabel: semanticLabel,
        // Cahaya lembut di sekeliling ikon aktif (ikut digradasi oleh mask).
        shadows: active
            ? [Shadow(color: glow.withValues(alpha: 0.45), blurRadius: size * 0.4)]
            : null,
      ),
    );
  }
}

/// Pembungkus ketukan: saat diketuk, isinya "memantul" (mengecil lalu
/// membesar sedikit lalu normal). Patuh pada pengaturan kurangi animasi.
class PopOnTap extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final ShapeBorder? customBorder;

  const PopOnTap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.customBorder,
  });

  @override
  State<PopOnTap> createState() => _PopOnTapState();
}

class _PopOnTapState extends State<PopOnTap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 360));
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.8), weight: 25),
    TweenSequenceItem(
        tween: Tween(begin: 0.8, end: 1.15)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 45),
    TweenSequenceItem(tween: Tween(begin: 1.15, end: 1.0), weight: 30),
  ]).animate(_c);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _tap() {
    if (!motionReduced(context)) _c.forward(from: 0);
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    return InkResponse(
      onTap: widget.onTap == null ? null : _tap,
      onLongPress: widget.onLongPress,
      customBorder: widget.customBorder,
      containedInkWell: widget.customBorder == null,
      child: ScaleTransition(scale: _scale, child: widget.child),
    );
  }
}

/// Pengganti IconButton: ikon gradien, memantul saat diketuk, target 48 dp.
/// Isi bisa ikon Material ([icon]) atau widget sendiri ([child]).
class ProIconButton extends StatelessWidget {
  final IconData? icon;
  final Widget? child;
  final String tooltip;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final double size;
  final bool active;

  const ProIconButton({
    super.key,
    this.icon,
    this.child,
    required this.tooltip,
    required this.onPressed,
    this.onLongPress,
    this.size = 24,
    this.active = true,
  }) : assert(icon != null || child != null);

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        child: PopOnTap(
          onTap: onPressed,
          onLongPress: onLongPress,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: child ??
                  (enabled
                      ? GradientIcon(icon!, size: size, active: active)
                      : Icon(icon,
                          size: size, color: Theme.of(context).disabledColor)),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Ikon AI bergaya Copilot
// ---------------------------------------------------------------------------

/// Ikon asisten AI dengan visor, mata berkedip, dan gerak mengambang lembut.
/// Saat [on] ikon beranimasi; saat mati tampil netral dan diam.
class AiSparkleIcon extends StatefulWidget {
  final bool on;
  final double size;
  final Color? color;
  final Color? colorB;
  final CopilotIconActivity activity;

  const AiSparkleIcon({
    super.key,
    this.on = true,
    this.size = 24,
    this.color,
    this.colorB,
    this.activity = CopilotIconActivity.ready,
  });

  @override
  State<AiSparkleIcon> createState() => _AiSparkleIconState();
}

class _AiSparkleIconState extends State<AiSparkleIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2800));

  void _sync({bool replayDone = false}) {
    final run = widget.on && !motionReduced(context);
    if (!run) {
      if (_c.isAnimating) _c.stop();
      _c.value = widget.activity == CopilotIconActivity.done ? 1 : 0;
      return;
    }
    final duration = widget.activity == CopilotIconActivity.thinking
        ? const Duration(milliseconds: 760)
        : widget.activity == CopilotIconActivity.done
            ? const Duration(milliseconds: 520)
            : const Duration(milliseconds: 2600);
    if (_c.duration != duration) {
      _c.stop();
      _c.value = 0;
      _c.duration = duration;
    }
    if (widget.activity == CopilotIconActivity.done) {
      if (replayDone || (!_c.isAnimating && _c.value == 0)) {
        _c.forward(from: 0);
      }
      return;
    }
    if (!_c.isAnimating) {
      _c.repeat(reverse: widget.activity != CopilotIconActivity.thinking);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(AiSparkleIcon old) {
    super.didUpdateWidget(old);
    _sync(
      replayDone: old.activity != widget.activity &&
          widget.activity == CopilotIconActivity.done,
    );
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final a = widget.color ?? s.primary;
    final b = widget.colorB ?? s.tertiary;
    return Semantics(
      label: widget.on
          ? 'Kopilot ${copilotIconActivityLabel(widget.activity)}'
          : 'AI nonaktif',
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => CustomPaint(
            painter: _SparklePainter(
              t: _c.value,
              on: widget.on,
              activity: widget.activity,
              a: a,
              b: b,
              off: s.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _SparklePainter extends CustomPainter {
  final double t;
  final bool on;
  final CopilotIconActivity activity;
  final Color a, b, off;

  _SparklePainter({
    required this.t,
    required this.on,
    required this.activity,
    required this.a,
    required this.b,
    required this.off,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final c = size.center(Offset.zero);
    final phase = t * math.pi * 2;
    final thinking = activity == CopilotIconActivity.thinking;
    final bob = on ? math.sin(phase) * r * (thinking ? 0.095 : 0.045) : 0.0;
    final tilt = on ? math.sin(phase + 0.55) * (thinking ? 0.105 : 0.055) : 0.0;
    final blinkPhase = (t * (thinking ? 3.4 : 2.15)) % 1.0;
    final blink =
        on && blinkPhase < 0.075 ? math.sin(math.pi * blinkPhase / 0.075) : 0.0;
    final eyeHeight = 1.0 - 0.9 * blink;

    canvas.save();
    canvas.translate(c.dx, c.dy + bob);
    canvas.rotate(tilt);
    canvas.scale(r * 0.96);

    if (on && thinking) {
      for (var i = 0; i < 3; i++) {
        final angle = phase + i * math.pi * 2 / 3;
        canvas.drawCircle(
          Offset(math.cos(angle) * 0.88, math.sin(angle) * 0.88),
          0.055,
          Paint()..color = b.withValues(alpha: 0.85),
        );
      }
    }

    final shell = Path()
      ..moveTo(-0.57, 0.22)
      ..cubicTo(-0.82, 0.08, -0.77, -0.34, -0.47, -0.48)
      ..cubicTo(-0.31, -0.83, 0.03, -0.82, 0.18, -0.57)
      ..cubicTo(0.49, -0.76, 0.82, -0.45, 0.70, -0.12)
      ..cubicTo(0.94, 0.12, 0.76, 0.47, 0.49, 0.49)
      ..cubicTo(0.32, 0.78, 0.05, 0.80, -0.12, 0.59)
      ..cubicTo(-0.39, 0.76, -0.77, 0.53, -0.57, 0.22)
      ..close();

    if (on) {
      canvas.drawPath(
        shell,
        Paint()
          ..color = a.withValues(alpha: 0.65)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.16),
      );
    }
    final shellPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: on
            ? const [Color(0xFF45D6FF), Color(0xFF765BFF), Color(0xFFFF6DB8)]
            : [off, off.withValues(alpha: 0.72)],
      ).createShader(const Rect.fromLTWH(-0.9, -0.9, 1.8, 1.8));
    canvas.drawPath(shell, shellPaint);

    // Glossy highlight gives the silhouette a soft, glass-like finish.
    canvas.drawOval(
      const Rect.fromLTWH(-0.38, -0.61, 0.43, 0.12),
      Paint()..color = Colors.white.withValues(alpha: on ? 0.38 : 0.18),
    );

    final visor = RRect.fromRectAndRadius(
      const Rect.fromLTRB(-0.54, -0.19, 0.54, 0.34),
      const Radius.circular(0.22),
    );
    canvas.drawRRect(
      visor,
      Paint()..color = on ? const Color(0xFF201A45) : const Color(0xFF424653),
    );
    canvas.drawRRect(
      visor,
      Paint()
        ..color = Colors.white.withValues(alpha: on ? 0.28 : 0.14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.035,
    );

    final eyeColor = on ? const Color(0xFFF4FCFF) : const Color(0xFFB8BDC9);
    for (final x in const [-0.25, 0.25]) {
      canvas.save();
      canvas.translate(x, 0.045);
      canvas.scale(1, eyeHeight.clamp(0.1, 1.0).toDouble());
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 0.14, height: 0.20),
        Paint()..color = eyeColor,
      );
      canvas.restore();
    }

    final smile = Path()
      ..moveTo(-0.10, 0.22)
      ..quadraticBezierTo(0, 0.29, 0.10, 0.22);
    canvas.drawPath(
      smile,
      Paint()
        ..color = on ? const Color(0xFF75E8FF) : const Color(0xFFB8BDC9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.035
        ..strokeCap = StrokeCap.round,
    );

    if (on && activity == CopilotIconActivity.done) {
      canvas.drawCircle(const Offset(0.64, -0.66), 0.22, Paint()..color = b);
      final check = Path()
        ..moveTo(0.54, -0.66)
        ..lineTo(0.61, -0.59)
        ..lineTo(0.75, -0.75);
      canvas.drawPath(
        check,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.055
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    } else if (on && activity == CopilotIconActivity.error) {
      canvas.drawCircle(const Offset(0.64, -0.66), 0.22, Paint()..color = a);
      canvas.drawCircle(
          const Offset(0.64, -0.71), 0.025, Paint()..color = Colors.white);
      canvas.drawLine(
        const Offset(0.64, -0.65),
        const Offset(0.64, -0.58),
        Paint()
          ..color = Colors.white
          ..strokeWidth = 0.05
          ..strokeCap = StrokeCap.round,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_SparklePainter o) =>
      o.t != t ||
      o.on != on ||
      o.activity != activity ||
      o.a != a ||
      o.b != b ||
      o.off != off;
}

// ---------------------------------------------------------------------------
// Tombol daya (on/off)
// ---------------------------------------------------------------------------

/// Simbol daya yang berubah warna halus (abu-abu <-> hijau berpendar).
class PowerGlyph extends StatelessWidget {
  final bool on;
  final double size;

  const PowerGlyph({super.key, required this.on, this.size = 24});

  @override
  Widget build(BuildContext context) {
    final offColor = Theme.of(context).colorScheme.onSurfaceVariant;
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: on ? const Color(0xFF2ECC71) : offColor),
      duration: motionReduced(context)
          ? Duration.zero
          : const Duration(milliseconds: 320),
      builder: (context, color, _) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _PowerPainter(color ?? offColor, on)),
      ),
    );
  }
}

class _PowerPainter extends CustomPainter {
  final Color color;
  final bool glow;
  _PowerPainter(this.color, this.glow);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide * 0.36;
    final w = size.shortestSide * 0.11;
    final rect = Rect.fromCircle(center: c, radius: r);
    final arcStart = -math.pi / 2 + 0.55;
    final arcSweep = 2 * math.pi - 1.1;
    final top = c + Offset(0, -r * 1.12);
    final mid = c + Offset(0, -r * 0.1);

    if (glow) {
      final g = Paint()
        ..color = color.withValues(alpha: 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 1.6
        ..strokeCap = StrokeCap.round
        ..maskFilter =
            MaskFilter.blur(BlurStyle.normal, size.shortestSide * 0.12);
      canvas.drawArc(rect, arcStart, arcSweep, false, g);
      canvas.drawLine(top, mid, g);
    }
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, arcStart, arcSweep, false, p);
    canvas.drawLine(top, mid, p);
  }

  @override
  bool shouldRepaint(_PowerPainter o) => o.color != color || o.glow != glow;
}

/// Tombol on/off AI untuk AppBar. Membaca dan mengubah AppState.copilotEnabled.
class AiPowerButton extends StatelessWidget {
  const AiPowerButton({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final on = app.copilotEnabled;
    return ProIconButton(
      tooltip: on
          ? 'AI aktif. Ketuk untuk mematikan'
          : 'AI nonaktif. Ketuk untuk menyalakan',
      onPressed: () => app.setCopilotEnabled(!on),
      child: PowerGlyph(on: on),
    );
  }
}

// ---------------------------------------------------------------------------
// Orb AI (pengganti FAB)
// ---------------------------------------------------------------------------

/// Tombol "Tanya AI" berbentuk orb: kilau beranimasi dan halo berdenyut.
/// Tidak punya saklar on/off: on/off AI diatur dari Pengaturan → Kopilot AI.
/// Saat AI mati, orb tidak ditampilkan sama sekali.
class AiOrbFab extends StatefulWidget {
  final VoidCallback onOpen;
  const AiOrbFab({super.key, required this.onOpen});

  @override
  State<AiOrbFab> createState() => _AiOrbFabState();
}

class _AiOrbFabState extends State<AiOrbFab>
    with SingleTickerProviderStateMixin {
  late final AnimationController _halo = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2000));
  CopilotIconActivity? _lastActivity;

  void _sync(bool on, CopilotIconActivity activity) {
    final run = on && !motionReduced(context);
    final changed = _lastActivity != activity;
    final duration = activity == CopilotIconActivity.thinking
        ? const Duration(milliseconds: 700)
        : activity == CopilotIconActivity.done
            ? const Duration(milliseconds: 520)
            : const Duration(milliseconds: 2000);
    if (!run) {
      if (_halo.isAnimating) _halo.stop();
      _halo.value = activity == CopilotIconActivity.done ? 1 : 0;
      _lastActivity = activity;
      return;
    }
    final durationChanged = _halo.duration != duration;
    if (durationChanged) {
      _halo.stop();
      _halo.duration = duration;
    }
    if (activity == CopilotIconActivity.done) {
      if (changed ||
          durationChanged ||
          (!_halo.isAnimating && _halo.value == 0)) {
        _halo.forward(from: 0);
      }
    } else if (changed || durationChanged || !_halo.isAnimating) {
      _halo.stop();
      _halo.repeat(reverse: activity != CopilotIconActivity.thinking);
    }
    _lastActivity = activity;
  }

  @override
  void dispose() {
    _halo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = context.select<AppState, bool>((a) => a.copilotEnabled);
    final chat = context.read<AppState>().copilot;

    return AnimatedBuilder(
      animation: chat,
      builder: (context, _) {
        final activity = copilotIconActivity(chat);
        _sync(on, activity);
        if (!on) return const SizedBox.shrink();
        return Semantics(
          button: true,
          label: 'Tanya AI',
          value: copilotIconActivityLabel(activity),
          onTap: widget.onOpen,
          excludeSemantics: true,
          child: AnimatedBuilder(
            animation: _halo,
            builder: (context, child) => SizedBox(
              width: 64,
              height: 64,
              child: child,
            ),
            child: PopOnTap(
              customBorder: const CircleBorder(),
              onTap: widget.onOpen,
              child: Center(
                child: CopilotMascot(
                  size: 52,
                  activity: activity,
                  animate: false, // halo orb sudah beranimasi
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
