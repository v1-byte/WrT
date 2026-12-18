import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/widgets/profile_location_preview.dart';

void main() {
  test('format tanggal dan jam bahasa Indonesia', () {
    expect(formatLocalDateTime(DateTime.utc(2026, 12, 9, 7, 5, 3)),
        'Rabu, 9 Desember 2026 · 07.05.03');
    expect(formatLocalDateTime(DateTime.utc(2027, 1, 3, 23, 59, 0)),
        'Minggu, 3 Januari 2027 · 23.59.00');
  });
}
