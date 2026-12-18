import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/theme/app_theme.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  final hi = x > y ? x : y;
  final lo = x < y ? x : y;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test('label chip terbaca (kontras >= 4.5) di semua palet, terang dan gelap', () {
    for (final brightness in Brightness.values) {
      for (final p in ThemePalette.all) {
        final theme = buildAppTheme(p.primary(brightness), brightness, accent: p.accent(brightness));
        final chip = theme.chipTheme;
        final where = '${p.id} ${brightness.name}';
        expect(
          _contrast(chip.labelStyle!.color!, chip.backgroundColor!),
          greaterThanOrEqualTo(4.5),
          reason: 'label tidak terpilih: $where',
        );
        expect(
          _contrast(chip.secondaryLabelStyle!.color!, chip.selectedColor!),
          greaterThanOrEqualTo(4.5),
          reason: 'label terpilih: $where',
        );
      }
    }
  });
}
