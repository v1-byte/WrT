import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/code_proposal.dart';

void main() {
  test('safeResult tidak membungkus string dengan tanda kutip', () {
    final out = safeResult('baris1\nbaris2');
    expect(out, 'baris1\nbaris2');
    expect(out.contains(r'\n'), isFalse);
    expect(out.startsWith('"'), isFalse);
  });

  test('safeResult tetap meng-encode non-string dan memotong 3000', () {
    expect(safeResult({'a': 1}), '{"a":1}');
    expect(safeResult('x' * 4000).length, 3001);
  });
}
