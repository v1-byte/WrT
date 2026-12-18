import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/geo_format.dart';
import 'package:wrt_flutter/services/ip_guard.dart';

void main() {
  test('formatDms', () {
    expect(formatDms(-6.2088, 106.8456), '6°12\'31.7"S 106°50\'44.2"E');
    expect(formatDms(40.7128, -74.006), '40°42\'46.1"N 74°0\'21.6"W');
    expect(formatDms(0, 0), '0°0\'0.0"N 0°0\'0.0"E');
  });

  test('formatDms tidak pernah menampilkan 60 detik/menit', () {
    final out = formatDms(10.99999999, 20.99999999);
    expect(out, isNot(contains('60.0"')));
    expect(out, isNot(contains("60'")));
  });

  test('formatUtcOffset', () {
    expect(formatUtcOffset(25200), 'UTC+7');
    expect(formatUtcOffset(19800), 'UTC+5:30');
    expect(formatUtcOffset(0), 'UTC±0');
    expect(formatUtcOffset(-18000), 'UTC\u22125');
    expect(formatUtcOffset(-12600), 'UTC\u22123:30');
  });

  test('localTimeAt dan format jam/tanggal', () {
    final now = DateTime.utc(2026, 12, 4, 23, 30, 5); // Jumat
    final wib = localTimeAt(25200, now);
    expect(formatClock(wib), '06:30:05');
    expect(formatDateId(wib), 'Sab, 5 Des 2026');
    final ny = localTimeAt(-18000, now);
    expect(formatClock(ny), '18:30:05');
    expect(formatDateId(ny), 'Jum, 4 Des 2026');
  });

  test('parseOpenMeteoInfo', () {
    final i = parseOpenMeteoInfo(
        '{"timezone":"Asia/Jakarta","timezone_abbreviation":"WIB","utc_offset_seconds":25200}');
    expect(i?.id, 'Asia/Jakarta');
    expect(i?.abbreviation, 'WIB');
    expect(i?.offsetSeconds, 25200);
    expect(parseOpenMeteoInfo('{"timezone":"UTC"}')?.offsetSeconds, isNull);
    expect(parseOpenMeteoInfo('{"timezone":"bad zone"}'), isNull);
  });

  test('idTimezoneInfo punya offset', () {
    expect(idTimezoneInfo(-6.2, 106.8)?.offsetSeconds, 25200);
    expect(idTimezoneInfo(-8.65, 115.2)?.abbreviation, 'WITA');
    expect(idTimezoneInfo(-2.5, 140.7)?.offsetSeconds, 32400);
    expect(idTimezoneInfo(40.7, -74.0), isNull);
  });

  test('lookupTimezoneInfo: sukses lalu cadangan', () async {
    final ok = await lookupTimezoneInfo(40.7, -74.0,
        fetchText: (u, p) async =>
            '{"timezone":"America/New_York","timezone_abbreviation":"EST","utc_offset_seconds":-18000}');
    expect(ok?.offsetSeconds, -18000);
    final fb = await lookupTimezoneInfo(-6.2, 106.8,
        fetchText: (u, p) async => throw Exception('offline'));
    expect(fb?.abbreviation, 'WIB');
  });
}
