import 'package:flutter/material.dart';
import 'motion.dart' show motionReduced;

/// Indikator langkah alur awal: Persetujuan → Pra-muat → Siap.
/// [current] 0..2; langkah sebelumnya ditandai selesai. Garis penghubung
/// terisi dengan animasi, lingkaran selesai berubah warna halus, dan langkah
/// aktif berdenyut dengan halo tipis.
class FlowSteps extends StatelessWidget {
  final int current;
  const FlowSteps({super.key, required this.current});

  static const _labels = ['Persetujuan', 'Pra-muat', 'Siap'];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final dur = motionReduced(context)
        ? Duration.zero
        : const Duration(milliseconds: 420);
    final children = <Widget>[];
    for (var i = 0; i < _labels.length; i++) {
      final done = i < current;
      final active = i == current;
      final color = (done || active)
          ? scheme.primary
          : scheme.onSurface.withValues(alpha: 0.35);
      children.add(Expanded(
        child: Column(
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  if (active) _Halo(color: scheme.primary),
                  AnimatedContainer(
                    duration: dur,
                    curve: Curves.easeOutCubic,
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: done ? scheme.primary : Colors.transparent,
                      border: Border.all(color: color, width: 1.6),
                    ),
                    child: done
                        ? Icon(Icons.check, size: 14, color: scheme.onPrimary)
                        : Text('${i + 1}',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: color)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(_labels[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                )),
          ],
        ),
      ));
      if (i < _labels.length - 1) {
        children.add(SizedBox(
          width: 28,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: SizedBox(
              height: 16,
              child: Center(
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: i < current ? 1 : 0),
                  duration: dur,
                  curve: Curves.easeOutCubic,
                  builder: (context, v, _) => SizedBox(
                    height: 1.6,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ColoredBox(
                            color: scheme.onSurface.withValues(alpha: 0.2),
                          ),
                        ),
                        Positioned.fill(
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: v,
                            child: ColoredBox(color: scheme.primary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ));
      }
    }
    return Semantics(
      label: 'Langkah ${current + 1} dari ${_labels.length}: ${_labels[current]}',
      child: ExcludeSemantics(child: Row(children: children)),
    );
  }
}

/// Cincin tipis yang memuai dan memudar di sekeliling langkah aktif.
class _Halo extends StatefulWidget {
  final Color color;
  const _Halo({required this.color});

  @override
  State<_Halo> createState() => _HaloState();
}

class _HaloState extends State<_Halo> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (motionReduced(context)) {
      _c.stop();
      _c.value = 0;
    } else if (!_c.isAnimating) {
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
    if (motionReduced(context)) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final p = Curves.easeOut.transform(_c.value);
          return Opacity(
            opacity: 0.55 * (1 - p),
            child: Transform.scale(
              scale: 1 + 0.9 * p,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: widget.color, width: 1.4),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
