import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/agent_core.dart';

void main() {
  group('detectStall', () {
    test('aksi sama berulang tanpa mengubah halaman dihentikan', () {
      expect(detectStall(['gulir', 'gulir', 'gulir'], [7, 7, 7]), isNotNull);
    });

    test('gulir yang terus mengubah halaman tidak dianggap berputar', () {
      expect(detectStall(['gulir', 'gulir', 'gulir'], [1, 2, 3]), isNull);
    });

    test('dua langkah sama belum cukup untuk dihentikan', () {
      expect(detectStall(['tap', 'tap'], [4, 4]), isNull);
    });

    test('halaman bolak-balik dua keadaan selama tiga putaran dihentikan', () {
      expect(
        detectStall(['a', 'b', 'a', 'b', 'a', 'b'], [1, 2, 1, 2, 1, 2]),
        isNotNull,
      );
    });

    test('bolak-balik yang belum tiga putaran belum dihentikan', () {
      expect(detectStall(['a', 'b', 'a', 'b', 'a'], [1, 2, 1, 2, 1]), isNull);
    });

    test('halaman yang terus maju tidak dihentikan', () {
      expect(
        detectStall(['a', 'b', 'c', 'd', 'e', 'f'], [1, 2, 3, 4, 5, 6]),
        isNull,
      );
    });

    test('daftar yang tidak sejajar tidak melempar galat', () {
      expect(detectStall(['a', 'b', 'c'], [1]), isNull);
    });
  });
}
