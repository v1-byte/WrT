import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion.dart' show motionReduced;

/// Inisial (maks. 2 huruf) dari nama perangkat.
/// "Pixel 8 Pro" -> "P8", "Galaxy" -> "GA", "" -> "".
String profileInitials(String name) {
  final words = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return '';
  if (words.length == 1) {
    return words.first.characters.take(2).toString().toUpperCase();
  }
  return (words[0].characters.first + words[1].characters.first).toUpperCase();
}

/// Ikon profil beranimasi:
/// - cincin gradien yang terus berputar,
/// - satelit kecil yang mengorbit cincin,
/// - halo yang berdenyut saat profil custom aktif,
/// - titik status (hijau = aktif, oranye = belum lengkap) dengan riak.
///
/// Patuh pada "Hapus animasi": semua gerak berhenti, tampilan tetap utuh.
class ProfileAvatar extends StatefulWidget {
  final String name;
  final bool active;
  final double size;

  const ProfileAvatar({
    super.key,
    required this.name,
    required this.active,
    this.size = 60,
  });

  @override
  State<ProfileAvatar> createState() => _ProfileAvatarState();
}

class _ProfileAvatarState extends State<ProfileAvatar>
    with TickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  bool? _reduced;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = motionReduced(context);
    if (reduced == _reduced) return;
    _reduced = reduced;
    if (reduced) {
      _loop.stop();
      _loop.value = 0.125;
      _enter.value = 1;
    } else {
      _loop.repeat();
      if (!_enter.isCompleted) _enter.forward();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = widget.size;
    final initials = profileInitials(widget.name);
    final statusColor =
        widget.active ? const Color(0xFF22C55E) : const Color(0xFFF59E0B);
    final ringColors = widget.active
        ? [scheme.primary, scheme.tertiary, scheme.secondary, scheme.primary]
        : [scheme.outline, scheme.outlineVariant, scheme.outline];

    return Semantics(
      label: widget.active
          ? 'Profil custom aktif: ${widget.name}'
          : 'Profil belum lengkap',
      child: ScaleTransition(
        scale: CurvedAnimation(parent: _enter, curve: Curves.elasticOut),
        child: SizedBox(
          width: s,
          height: s,
          child: AnimatedBuilder(
            animation: _loop,
            builder: (context, _) {
              final t = _loop.value;
              return Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _RingPainter(
                        t: t,
                        colors: ringColors,
                        halo: widget.active ? scheme.primary : null,
                      ),
                    ),
                  ),
                  // Cakram dalam: gradien + inisial (atau ikon bila nama kosong)
                  Container(
                    width: s * 0.64,
                    height: s * 0.64,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: widget.active
                            ? [
                                Color.lerp(scheme.primary, Colors.white, 0.25)!,
                                scheme.primary,
                                scheme.tertiary,
                              ]
                            : [
                                scheme.surfaceContainerHighest,
                                scheme.surfaceContainerHigh,
                                scheme.surfaceContainerHighest,
                              ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: (widget.active ? scheme.primary : Colors.black)
                              .withValues(alpha: 0.25),
                          blurRadius: s * 0.15,
                          offset: Offset(0, s * 0.04),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: initials.isEmpty
                        ? Icon(
                            Icons.person_outline,
                            size: s * 0.34,
                            color: widget.active
                                ? scheme.onPrimary
                                : scheme.onSurfaceVariant,
                          )
                        : Text(
                            initials,
                            style: TextStyle(
                              fontSize: s * 0.24,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: widget.active
                                  ? scheme.onPrimary
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                  ),
                  // Titik status + riak
                  Positioned(
                    right: s * 0.04,
                    bottom: s * 0.04,
                    child: _StatusDot(
                      size: s * 0.2,
                      color: statusColor,
                      border: scheme.surface,
                      ping: _reduced == true ? 0 : (t * 4) % 1.0,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  final double size;
  final Color color;
  final Color border;
  final double ping; // 0..1, 0 = tanpa riak

  const _StatusDot({
    required this.size,
    required this.color,
    required this.border,
    required this.ping,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (ping > 0)
            Transform.scale(
              scale: 1 + ping * 1.2,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.45 * (1 - ping)),
                ),
              ),
            ),
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(color: border, width: size * 0.18),
            ),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double t;
  final List<Color> colors;
  final Color? halo;

  _RingPainter({required this.t, required this.colors, this.halo});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final ringR = r * 0.84;
    final stroke = r * 0.09;
    final angle = t * 2 * math.pi;

    // Halo berdenyut (dua denyut per putaran).
    if (halo != null) {
      final pulse = (math.sin(angle * 2) + 1) / 2;
      canvas.drawCircle(
        c,
        r * (0.9 + 0.08 * pulse),
        Paint()
          ..color = halo!.withValues(alpha: 0.10 + 0.18 * pulse)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.12),
      );
    }

    // Lintasan tipis di bawah cincin.
    canvas.drawCircle(
      c,
      ringR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke * 0.45
        ..color = colors.first.withValues(alpha: 0.18),
    );

    // Cincin gradien berputar (busur 300°, celah di ujung).
    final rect = Rect.fromCircle(center: c, radius: ringR);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        colors: colors,
        transform: GradientRotation(angle),
      ).createShader(rect);
    canvas.drawArc(rect, angle, math.pi * 2 * 0.83, false, ring);

    // Satelit mengorbit berlawanan arah, sedikit lebih cepat.
    final a2 = -angle * 1.5 - math.pi / 2;
    final p = c + Offset(math.cos(a2), math.sin(a2)) * ringR;
    canvas.drawCircle(
      p,
      stroke * 0.95,
      Paint()
        ..color = colors.first.withValues(alpha: 0.5)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, stroke),
    );
    canvas.drawCircle(p, stroke * 0.6, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.t != t || old.halo != halo || old.colors != colors;
}
