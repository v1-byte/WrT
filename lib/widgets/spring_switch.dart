import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'motion.dart';

/// Saklar berpegas: kenop meluncur dengan fisika pegas (sedikit melewati
/// ujung lalu kembali), melebar saat ditekan, dan memberi getaran halus.
///
/// Patuh pada "Hapus animasi": kenop langsung pindah tanpa pegas.
/// [onChanged] null = nonaktif (pudar, tidak merespons ketukan).
class SpringSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const SpringSwitch({super.key, required this.value, required this.onChanged});

  @override
  State<SpringSwitch> createState() => _SpringSwitchState();
}

class _SpringSwitchState extends State<SpringSwitch>
    with SingleTickerProviderStateMixin {
  static const _trackW = 52.0;
  static const _trackH = 32.0;
  static const _thumb = 24.0;
  static const _thumbPressed = 30.0;
  static const _pad = 4.0;
  static const _spring = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 21,
  );

  // Unbounded: nilai boleh sedikit melewati 0..1 saat pegas memantul.
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: widget.value ? 1 : 0,
  );
  bool _pressed = false;

  bool get _enabled => widget.onChanged != null;

  @override
  void didUpdateWidget(SpringSwitch old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _moveTo(widget.value ? 1 : 0);
  }

  void _moveTo(double target) {
    if (motionReduced(context)) {
      _c.value = target;
      return;
    }
    _c.animateWith(SpringSimulation(_spring, _c.value, target, _c.velocity));
  }

  void _toggle() {
    if (!_enabled) return;
    HapticFeedback.selectionClick();
    widget.onChanged!(!widget.value);
  }

  void _setPressed(bool v) {
    if (!_enabled || _pressed == v) return;
    setState(() => _pressed = v);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduced = motionReduced(context);
    final thumbW = _pressed ? _thumbPressed : _thumb;
    return Semantics(
      toggled: widget.value,
      enabled: _enabled,
      onTap: _enabled ? _toggle : null,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _setPressed(true),
          onTapCancel: () => _setPressed(false),
          onTapUp: (_) => _setPressed(false),
          onTap: _toggle,
          child: Opacity(
            opacity: _enabled ? 1 : 0.4,
            child: RepaintBoundary(
              child: SizedBox(
                width: _trackW,
                height: _trackH,
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (context, _) {
                    final t = _c.value;
                    final tc = t.clamp(0.0, 1.0);
                    final track = Color.lerp(
                      scheme.surfaceContainerHighest,
                      scheme.primary,
                      tc,
                    )!;
                    final thumb = Color.lerp(
                      scheme.outline,
                      scheme.onPrimary,
                      tc,
                    )!;
                    final travel = _trackW - _pad * 2 - thumbW;
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        color: track,
                        borderRadius: BorderRadius.circular(_trackH / 2),
                        border: Border.all(
                          color: Color.lerp(
                            scheme.outlineVariant,
                            Colors.transparent,
                            tc,
                          )!,
                        ),
                      ),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: _pad + travel * t,
                            top: (_trackH - _thumb) / 2 - 1,
                            child: AnimatedContainer(
                              duration: reduced
                                  ? Duration.zero
                                  : const Duration(milliseconds: 110),
                              curve: Curves.easeOut,
                              width: thumbW,
                              height: _thumb,
                              decoration: BoxDecoration(
                                color: thumb,
                                borderRadius: BorderRadius.circular(_thumb / 2),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pengganti [SwitchListTile] yang memakai [SpringSwitch]. Parameter yang
/// didukung sama dengan yang dipakai di app ini.
class SpringSwitchListTile extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? title;
  final Widget? subtitle;
  final Widget? secondary;
  final EdgeInsetsGeometry? contentPadding;

  const SpringSwitchListTile({
    super.key,
    required this.value,
    required this.onChanged,
    this.title,
    this.subtitle,
    this.secondary,
    this.contentPadding,
  });

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: ListTile(
        contentPadding: contentPadding,
        leading: secondary,
        title: title,
        subtitle: subtitle,
        trailing: SpringSwitch(value: value, onChanged: onChanged),
        enabled: onChanged != null,
        onTap: onChanged == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onChanged!(!value);
              },
      ),
    );
  }
}
