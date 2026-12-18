import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/apk_reader.dart';
import 'package:wrt_flutter/services/shell_sandbox.dart';

void main() {
  test('daftar izin dan kurungan jalur', () {
    expect(checkCommand('ls -la'), isNull);
    for (final bad in ['su', 'ls /sdcard', 'cat ../x', 'ls; id', 'grep -f/etc/hosts a']) {
      expect(checkCommand(bad), isNotNull, reason: bad);
    }
  });

  test('berkas rusak tidak membuat crash', () {
    expect(dexUrls(Uint8List(4)), isEmpty);
    expect(parseAxml(Uint8List(8)), isEmpty);
    expect(signerSha256(Uint8List(40)), isNull);
  });

  test('parseAxml menolak input sangat besar dan pool string dengan count rusak', () {
    expect(parseAxml(Uint8List(16 * 1024 * 1024 + 1)), isEmpty);
    final malformed = Uint8List(36);
    // Chunk string-pool mulai pada offset 8; claim ukuran chunk yang valid,
    // tetapi count string melampaui tabel offset yang disediakan.
    malformed[8] = 1;
    malformed[12] = 28;
    malformed[16] = 1;
    malformed[17] = 0;
    malformed[20] = 0;
    malformed[21] = 0;
    malformed[22] = 0;
    malformed[23] = 0;
    expect(parseAxml(malformed), isEmpty);
  });

  test('parseAxml menolak chunk resource-ID terpotong tanpa melempar', () {
    final malformed = Uint8List(17);
    malformed[8] = 0x80;
    malformed[9] = 0x01;
    malformed[12] = 9; // ukuran chunk menyisakan satu byte, bukan satu uint32
    expect(parseAxml(malformed), isEmpty);
  });
}
