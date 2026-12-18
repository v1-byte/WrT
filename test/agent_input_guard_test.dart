import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Mode Agen menandai cc-* dan one-time-code sebagai sensitif', () {
    final source = File('lib/screens/webview_screen.dart').readAsStringSync();
    expect(source, contains("v==='one-time-code'||/^cc-/.test(v)"));
    expect(source, contains("ty==='password'||ac.some(function(v)"));
    expect(source, contains('DENIED_SENSITIVE_INPUT'));
    // Both tap and type guards are present in addition to snapshot annotation.
    expect(RegExp(r'DENIED_SENSITIVE_INPUT').allMatches(source).length, greaterThanOrEqualTo(2));
    expect(source, contains('kolom pembayaran/kode verifikasi/kata sandi'));
  });
}
