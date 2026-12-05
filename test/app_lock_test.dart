import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/app_lock.dart';

void main() {
  final t0 = DateTime(2026, 12, 4, 10);

  test('kunci mati: tidak pernah mengunci ulang', () {
    expect(shouldRelock(enabled: false, pausedAt: t0, now: t0.add(const Duration(hours: 1)), graceSeconds: 0), isFalse);
  });

  test('tidak pernah ke latar belakang: tidak mengunci ulang', () {
    expect(shouldRelock(enabled: true, pausedAt: null, now: t0, graceSeconds: 0), isFalse);
  });

  test('jeda 0 = langsung', () {
    expect(shouldRelock(enabled: true, pausedAt: t0, now: t0, graceSeconds: 0), isTrue);
  });

  test('di bawah jeda tidak mengunci, di atas jeda mengunci', () {
    expect(shouldRelock(enabled: true, pausedAt: t0, now: t0.add(const Duration(seconds: 29)), graceSeconds: 30), isFalse);
    expect(shouldRelock(enabled: true, pausedAt: t0, now: t0.add(const Duration(seconds: 30)), graceSeconds: 30), isTrue);
  });

  test('jam mundur dianggap tidak aman', () {
    expect(shouldRelock(enabled: true, pausedAt: t0, now: t0.subtract(const Duration(minutes: 5)), graceSeconds: 300), isTrue);
  });

  test('LockSuppress aktif selama blok berjalan', () async {
    expect(LockSuppress.active, isFalse);
    await LockSuppress.run(() async => expect(LockSuppress.active, isTrue));
    expect(LockSuppress.active, isFalse);
  });

  test('label jeda', () {
    expect(lockGraceOptions.map(lockGraceLabel), ['Langsung', '30 dtk', '1 mnt', '5 mnt']);
  });
}
