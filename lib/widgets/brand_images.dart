import 'package:flutter/material.dart';

import 'pro_icons.dart' show CopilotIconActivity, copilotIconActivityLabel;

/// Logo "AiC-C". Dipakai di mana pun AICC disebut, menggantikan teks.
class AiccLogo extends StatelessWidget {
  final double height;
  const AiccLogo({super.key, this.height = 22});

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/brand/aicc_logo.webp',
        height: height,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        semanticLabel: 'AiC-C',
        errorBuilder: (_, __, ___) => Text(
          'AiC-C',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: height * 0.7),
        ),
      );
}

/// Ikon Kopilot: kepala robot dari GIF. [activity] menampilkan titik status kecil dan,
/// saat berpikir, denyut halus (dimatikan bila pengguna mengurangi animasi).
class CopilotMascot extends StatefulWidget {
  final double size;
  final CopilotIconActivity activity;
  final bool on;

  /// Matikan bila pemanggil sudah punya animasi sendiri (misalnya halo orb).
  final bool animate;

  const CopilotMascot({
    super.key,
    this.size = 28,
    this.activity = CopilotIconActivity.ready,
    this.on = true,
    this.animate = true,
  });

  @override
  State<CopilotMascot> createState() => _CopilotMascotState();
}

class _CopilotMascotState extends State<CopilotMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(CopilotMascot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final run = widget.animate &&
        widget.on &&
        !reduce &&
        widget.activity == CopilotIconActivity.thinking;
    if (run) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else if (_c.isAnimating || _c.value != 0) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static const _gray = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    Widget img = Image.asset(
      'assets/brand/copilot_mascot.webp',
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, __, ___) => Icon(Icons.smart_toy_outlined, size: size),
    );
    if (!widget.on) {
      img = Opacity(opacity: 0.45, child: ColorFiltered(colorFilter: _gray, child: img));
    }
    final dot = switch (widget.activity) {
      CopilotIconActivity.done => const Color(0xFF3DDC84),
      CopilotIconActivity.error => const Color(0xFFFF3D3D),
      _ => null,
    };
    return Semantics(
      image: true,
      label: 'Kopilot ${copilotIconActivityLabel(widget.activity)}',
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _c,
                builder: (_, child) =>
                    Transform.scale(scale: 1 + 0.08 * _c.value, child: child),
                child: img,
              ),
            ),
            if (widget.on && dot != null)
              Positioned(
                right: -size * 0.04,
                bottom: -size * 0.04,
                child: Container(
                  width: size * 0.3,
                  height: size * 0.3,
                  decoration: BoxDecoration(
                    color: dot,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.black54, width: size * 0.03),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
