import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/services/readiness.dart';

void main() {
  test('semua belum: 4 butir wajib belum beres', () {
    final items = buildReadiness(const ReadinessInputs());
    expect(readinessReady(items), isFalse);
    expect(readinessMissingRequired(items), 4);
  });

  test('butir opsional tidak menghalangi kesiapan', () {
    final items = buildReadiness(const ReadinessInputs(
      devOptions: true,
      mockAppSelected: true,
      notifications: true,
      batteryExempt: true,
    ));
    expect(readinessReady(items), isTrue);
    expect(items.where((e) => !e.required && !e.done), isNotEmpty);
  });

  test('satu wajib kurang = belum siap', () {
    final items = buildReadiness(const ReadinessInputs(
      devOptions: true,
      mockAppSelected: true,
      notifications: true,
    ));
    expect(readinessReady(items), isFalse);
    expect(items.firstWhere((e) => e.id == ReadinessId.battery).done, isFalse);
  });

  test('fromNative membaca peta native', () {
    final i = ReadinessInputs.fromNative({
      'devOptions': true,
      'appSelected': true,
      'notifications': false,
      'batteryExempt': true,
      'overlay': true,
      'proxySupported': true,
      'sdk': 34,
    }, locationPermission: true);
    expect(i.devOptions && i.mockAppSelected && i.batteryExempt && i.overlay, isTrue);
    expect(i.notifications, isFalse);
    expect(i.sdk, 34);
  });
}
