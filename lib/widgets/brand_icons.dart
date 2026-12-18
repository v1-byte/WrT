import 'package:flutter/material.dart';
import 'pro_icons.dart' show GradientIcon;

/// Ikon yang berputar satu kali setiap kali widget ini dibuat.
/// Dipakai pada ikon terpilih di bilah bawah: setiap kali tab diklik, ikon
/// (bumi untuk WRT Web, gear untuk WRT Droid) berputar satu putaran.
class SpinOnMount extends StatefulWidget {
  final Widget child;
  final Duration duration;

  const SpinOnMount({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 900),
  });

  @override
  State<SpinOnMount> createState() => _SpinOnMountState();
}

class _SpinOnMountState extends State<SpinOnMount>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  @override
  void initState() {
    super.initState();
    _spin();
  }

  void _spin() {
    if (_reduceMotion()) return;
    _controller.forward(from: 0);
  }

  bool _reduceMotion() {
    // Hormati pengaturan "kurangi animasi" di perangkat.
    return WidgetsBinding.instance.platformDispatcher.accessibilityFeatures
        .disableAnimations;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _controller,
      child: widget.child,
    );
  }
}

/// Cahaya lembut di belakang ikon bilah bawah yang sedang terpilih.
class _NavGlow extends StatelessWidget {
  final bool on;
  final Widget child;
  const _NavGlow({required this.on, required this.child});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.primary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: on
            ? [BoxShadow(color: c.withValues(alpha: 0.38), blurRadius: 16)]
            : const [],
      ),
      child: child,
    );
  }
}

/// Ikon bumi (WRT Web). Terpilih: bergradien, berpendar, dan berputar satu kali.
class GlobeNavIcon extends StatelessWidget {
  final bool selected;

  const GlobeNavIcon({super.key, required this.selected});

  @override
  Widget build(BuildContext context) {
    if (!selected) return const Icon(Icons.public_outlined);
    return _NavGlow(
      on: true,
      child: SpinOnMount(
        key: const ValueKey('globe-spin'),
        child: const GradientIcon(Icons.public),
      ),
    );
  }
}

/// Ikon Android dengan gear kecil (WRT Droid). Gear berputar saat terpilih.
class AndroidGearNavIcon extends StatelessWidget {
  final bool selected;

  const AndroidGearNavIcon({super.key, required this.selected});

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color;
    final gear = Icon(Icons.settings, size: 12, color: color);
    final spinningGear = selected
        ? SpinOnMount(key: const ValueKey('gear-spin'), child: gear)
        : gear;
    return SizedBox(
      width: 24,
      height: 24,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          _NavGlow(
            on: selected,
            child: selected
                ? const GradientIcon(Icons.android)
                : const Icon(Icons.android_outlined),
          ),
          Positioned(
            right: -4,
            bottom: -2,
            child: spinningGear,
          ),
        ],
      ),
    );
  }
}

/// Ikon satelit kecil yang bergerak naik-turun pelan. Dipakai sebagai penanda
/// profil pengguna yang sudah lengkap (Setting profil terisi semua).
class FloatingSatelliteIcon extends StatefulWidget {
  final Color? color;
  final double size;

  const FloatingSatelliteIcon({super.key, this.color, this.size = 20});

  @override
  State<FloatingSatelliteIcon> createState() => _FloatingSatelliteIconState();
}

class _FloatingSatelliteIconState extends State<FloatingSatelliteIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void initState() {
    super.initState();
    final disable = WidgetsBinding
        .instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    if (!disable) _controller.repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final dy = (_controller.value - 0.5) * 4; // gerak kecil ±2 px
        return Transform.translate(offset: Offset(0, dy), child: child);
      },
      child: Icon(
        Icons.satellite_alt,
        size: widget.size,
        color: widget.color,
        semanticLabel: 'Profil perangkat sudah lengkap',
      ),
    );
  }
}
