import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/theme/aicc_colors.dart';

/// Menjaga warna AiCC di Dart dan Kotlin tetap sama persis.
void main() {
  test('AiccColors.kt sama dengan aicc_colors.dart', () {
    final file = File(
      'android/app/src/main/kotlin/com/frostbyte/wrt/overlay/AiccColors.kt',
    );
    final kotlin = file.readAsStringSync();

    int kt(String name) {
      final m = RegExp('const val $name = 0x([0-9A-Fa-f]{8})\\.toInt\\(\\)')
          .firstMatch(kotlin);
      expect(m, isNotNull, reason: '$name tidak ditemukan di AiccColors.kt');
      return int.parse(m!.group(1)!, radix: 16);
    }

    expect(kt('NEON'), AiccColors.neon.toARGB32());
    expect(kt('NEON_DEEP'), AiccColors.neonDeep.toARGB32());
    expect(kt('INK'), AiccColors.ink.toARGB32());
    expect(kt('SAFE'), AiccColors.safe.toARGB32());
    expect(kt('WARN'), AiccColors.warn.toARGB32());
    expect(kt('DANGER'), AiccColors.danger.toARGB32());
    expect(kt('GOLD'), AiccColors.gold.toARGB32());
    expect(kt('GOLD_DARK'), AiccColors.goldDark.toARGB32());
  });
}
