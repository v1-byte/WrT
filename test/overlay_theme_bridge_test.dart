import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/native_bridge.dart';

void main() {
  test('tema W-Enggine tak dikenal jatuh ke wrt, sama dengan Kotlin', () {
    expect(NativeBridge.normalizeOverlayTheme(null), 'wrt');
    expect(NativeBridge.normalizeOverlayTheme(''), 'wrt');
    expect(NativeBridge.normalizeOverlayTheme('neon'), 'wrt');
    for (final m in const ['wrt', 'system', 'dark', 'light']) {
      expect(NativeBridge.normalizeOverlayTheme(m), m);
    }
  });

  test('mode partikel tak dikenal jatuh ke full, sama dengan Kotlin', () {
    expect(NativeBridge.normalizeParticleMode(null), 'full');
    expect(NativeBridge.normalizeParticleMode('neon'), 'full');
    for (final m in const ['off', 'saver', 'full']) {
      expect(NativeBridge.normalizeParticleMode(m), m);
    }
  });
}
