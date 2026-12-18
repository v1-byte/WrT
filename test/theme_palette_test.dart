import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/theme/app_theme.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  const orangeLight = Color(0xFFF26B0F);
  const orangeDark = Color(0xFFFF8A1F);

  for (final b in [Brightness.light, Brightness.dark]) {
    final s = wrtColorScheme(b == Brightness.light ? orangeLight : orangeDark, b);

    test('pasangan warna teks dan latar >= 4,5:1 ($b)', () {
      final pairs = <String, (Color, Color)>{
        'primary': (s.primary, s.onPrimary),
        'secondary': (s.secondary, s.onSecondary),
        'tertiary': (s.tertiary, s.onTertiary),
        'surface': (s.surface, s.onSurface),
        'primaryContainer': (s.primaryContainer, s.onPrimaryContainer),
        'secondaryContainer': (s.secondaryContainer, s.onSecondaryContainer),
        'tertiaryContainer': (s.tertiaryContainer, s.onTertiaryContainer),
        'inverse': (s.inverseSurface, s.onInverseSurface),
      };
      pairs.forEach((name, p) {
        expect(_contrast(p.$1, p.$2), greaterThanOrEqualTo(4.5), reason: name);
      });
    });

    test('palet: utama oranye, aksen cyan ($b)', () {
      expect(s.primary, b == Brightness.light ? orangeLight : orangeDark);
      // cyan: hijau dan biru tinggi, merah rendah
      final c = s.secondary;
      expect(c.r < 0.3 && c.g > 0.5 && c.b > 0.6, isTrue);
    });
  }

  test('tema terbentuk tanpa error dan kartu tembus pandang', () {
    final t = buildAppTheme(orangeDark, Brightness.dark);
    expect(t.cardTheme.color!.a, lessThan(0.2));
    expect(t.scaffoldBackgroundColor.a, 1.0); // latar tetap buram
  });

  for (final palette in ThemePalette.all) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      test('palet ${palette.id} terbaca pada $brightness', () {
        final scheme = wrtColorScheme(
          palette.primary(brightness),
          brightness,
          accent: palette.accent(brightness),
        );
        final pairs = <(Color, Color)>[
          (scheme.primary, scheme.onPrimary),
          (scheme.secondary, scheme.onSecondary),
          (scheme.tertiary, scheme.onTertiary),
          (scheme.primaryContainer, scheme.onPrimaryContainer),
          (scheme.secondaryContainer, scheme.onSecondaryContainer),
          (scheme.tertiaryContainer, scheme.onTertiaryContainer),
          (scheme.surface, scheme.onSurface),
        ];
        for (final pair in pairs) {
          expect(_contrast(pair.$1, pair.$2), greaterThanOrEqualTo(4.5));
        }
      });
    }
  }
}
