import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/identity_profile.dart';

void main() {
  const base = IdentityProfile(id: 'p');

  test('tanpa model dan tanpa UA manual: UA bawaan WebView (kosong)', () {
    expect(base.effectiveUserAgent, '');
  });

  test('UA disusun dari model dan versi Android', () {
    final p = base.copyWith(deviceModel: 'SM-S918B', androidVersion: '13');
    expect(
      p.effectiveUserAgent,
      'Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/121.0.0.0 Mobile Safari/537.36',
    );
  });

  test('UA manual menimpa model', () {
    final p = base.copyWith(userAgent: 'MyUA/1.0', deviceModel: 'Pixel 8');
    expect(p.effectiveUserAgent, 'MyUA/1.0');
  });

  test('model dibersihkan dari karakter yang merusak UA', () {
    final p = base
        .copyWith(deviceModel: 'Pixel 8); evil(', androidVersion: '14; x')
        .sanitized();
    expect(p.deviceModel, 'Pixel 8 evil');
    expect(p.androidVersion, '14');
    expect(p.effectiveUserAgent, isNot(contains(';  ')));
    expect(p.effectiveUserAgent, contains('(Linux; Android 14; Pixel 8 evil)'));
  });

  test('versi Android kosong atau tidak valid kembali ke 14', () {
    expect(IdentityProfile.cleanAndroidVersion(''), '14');
    expect(IdentityProfile.cleanAndroidVersion('abc'), '14');
    expect(IdentityProfile.cleanAndroidVersion('13.1'), '13.1');
  });

  test('JSON bolak-balik dan profil lama tanpa field baru', () {
    final p = base.copyWith(deviceModel: 'Pixel 8', androidVersion: '15');
    final back = IdentityProfile.fromJsonString(p.toJsonString());
    expect(back.deviceModel, 'Pixel 8');
    expect(back.androidVersion, '15');

    final old = IdentityProfile.fromJson({'id': 'x', 'name': 'Lama'});
    expect(old.deviceModel, '');
    expect(old.androidVersion, '14');
  });
}
