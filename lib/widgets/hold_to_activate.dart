import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'shield_badge.dart';

/// Tombol yang harus ditahan sampai penuh. Selama ditahan, cincin dan isi
/// tombol terisi; saat penuh, perisai mengunci, ponsel bergetar, lalu
/// [onActivated] dipanggil. Dilepas sebelum penuh = batal.
///
/// Aksesibilitas: pembaca layar mengaktifkan lewat ketukan dua kali tanpa
/// perlu menahan.
class HoldToActivateButton extends StatefulWidget {
  final String label;
  final String holdingLabel;
  final String doneLabel;
  final String hintLabel;
  final String busyLabel;
  final bool busy;
  final bool compact;
  final Duration holdDuration;
  final VoidCallback? onActivated;

  const HoldToActivateButton({
    super.key,
    required this.label,
    required this.onActivated,
    this.holdingLabel = 'Terus tahan…',
    this.doneLabel = 'Terkunci',
    this.hintLabel = 'Tahan sampai penuh',
    this.busyLabel = 'Menerapkan…',
    this.busy = false,
    this.compact = false,
    this.holdDuration = const Duration(milliseconds: 900),
  });

  @override
  State<HoldToActivateButton> createState() => _HoldToActivateButtonState();
}

class _HoldToActivateButtonState extends State<HoldToActivateButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.holdDuration,
    reverseDuration: const Duration(milliseconds: 260),
  );
  bool _fired = false;
  bool _hint = false;
  int _tick = 0;

  bool get _enabled => widget.onActivated != null && !widget.busy;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onTick);
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed && !_fired) _fire();
    });
  }

  void _onTick() {
    final stage = (_c.value * 3).floor(); // 0,1,2,3
    if (_c.status == AnimationStatus.forward && stage > _tick && stage < 3) {
      HapticFeedback.lightImpact();
    }
    _tick = stage;
  }

  void _fire() {
    _fired = true;
    HapticFeedback.heavyImpact();
    widget.onActivated?.call();
    Future.delayed(const Duration(milliseconds: 800), () {
      if (!mounted) return;
      _fired = false;
      _c.reverse();
    });
  }

  void _down() {
    if (!_enabled || _fired) return;
    setState(() => _hint = false);
    _tick = 0;
    HapticFeedback.selectionClick();
    _c.forward();
  }

  void _up({required bool cancelled}) {
    if (_fired) return;
    final early = _c.value < 0.25;
    _c.reverse();
    if (!cancelled && early && _enabled) {
      setState(() => _hint = true);
      Future.delayed(const Duration(milliseconds: 1400), () {
        if (mounted) setState(() => _hint = false);
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final h = widget.compact ? 44.0 : 54.0;
    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.busy ? widget.busyLabel : widget.label,
      onTap: _enabled && !_fired
          ? () {
              _fired = true;
              widget.onActivated?.call();
              Future.delayed(const Duration(milliseconds: 400), () {
                if (mounted) _fired = false;
              });
            }
          : null,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _down(),
          onTapUp: (_) => _up(cancelled: false),
          onTapCancel: () => _up(cancelled: true),
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final v = _c.value;
              final full = v >= 1;
              final text = widget.busy
                  ? widget.busyLabel
                  : full
                      ? widget.doneLabel
                      : v > 0
                          ? widget.holdingLabel
                          : (_hint ? widget.hintLabel : widget.label);
              return AnimatedScale(
                scale: full ? 1.02 : 1,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutBack,
                child: Opacity(
                  opacity: _enabled || widget.busy ? 1 : 0.5,
                  child: Container(
                    height: h,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(h / 2),
                      color: scheme.primary.withValues(alpha: 0.10),
                      border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.55)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(children: [
                      Positioned.fill(
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: v,
                          child: Container(
                            color: scheme.primary.withValues(alpha: 0.30),
                            alignment: Alignment.centerRight,
                            child: Container(
                                width: 3,
                                color: scheme.primary
                                    .withValues(alpha: v > 0 && !full ? 0.9 : 0)),
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: Row(children: [
                          SizedBox(
                            width: h,
                            height: h,
                            child: Center(
                              child: widget.busy
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : SizedBox(
                                      width: h - 12,
                                      height: h - 12,
                                      child: CustomPaint(
                                        painter: _RingPainter(
                                            v, scheme.primary, scheme.outline),
                                        child: Padding(
                                          padding: const EdgeInsets.all(7),
                                          child: ShieldBadge(
                                            size: h - 26,
                                            state: full
                                                ? ShieldState.active
                                                : ShieldState.off,
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(right: h / 2),
                              child: Text(
                                text,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ]),
                      ),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double v;
  final Color color, track;
  _RingPainter(this.v, this.color, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(1.5);
    canvas.drawArc(
      r,
      0,
      6.2832,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = track.withValues(alpha: 0.35),
    );
    if (v > 0) {
      canvas.drawArc(
        r,
        -1.5708,
        6.2832 * v,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.v != v || old.color != color || old.track != track;
}
