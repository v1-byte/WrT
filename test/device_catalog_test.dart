import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/device_catalog.dart';
import 'package:wrt_flutter/models/device_profile.dart';
import 'package:wrt_flutter/models/identity_profile.dart';

void main() {
  const base = IdentityProfile(id: 'p');

  DeviceProfile device(String name) => DeviceProfile(
        name: name,
        ip: '192.168.1.10',
        location: 'Jakarta',
        email: 'saya@gmail.com',
      );

  group('findDeviceSpec', () {
    test('nama pemasaran, kode model, dan awalan merek sama-sama cocok', () {
      for (final input in [
        'Galaxy S23 Ultra',
        'galaxy s23 ultra',
        'Samsung Galaxy S23 Ultra',
        'S23 Ultra',
        'SM-S918B',
        'sm s918b',
      ]) {
        expect(findDeviceSpec(input)?.uaModel, 'SM-S918B', reason: input);
      }
    });

    test('S23 dan S23 Ultra tidak tertukar', () {
      expect(findDeviceSpec('Galaxy S23')?.uaModel, 'SM-S911B');
      expect(findDeviceSpec('Galaxy S23 Ultra')?.uaModel, 'SM-S918B');
    });

    test('Pixel dengan dan tanpa awalan Google', () {
      expect(findDeviceSpec('Pixel 8')?.uaModel, 'Pixel 8');
      expect(findDeviceSpec('Google Pixel 8')?.uaModel, 'Pixel 8');
      expect(findDeviceSpec('Pixel 7a')?.name, 'Pixel 7a');
      expect(findDeviceSpec('Pixel 7')?.name, 'Pixel 7');
    });

    test('tidak dikenal atau kosong -> null', () {
      expect(findDeviceSpec('Ponsel Antah Berantah'), isNull);
      expect(findDeviceSpec(''), isNull);
      expect(findDeviceSpec('   '), isNull);
      expect(findDeviceSpec('Samsung'), isNull);
    });
  });

  group('katalog diperluas', () {
    test('S24+ / S23+ tidak tertukar dengan versi biasa', () {
      expect(findDeviceSpec('Galaxy S24+')?.uaModel, 'SM-S926B');
      expect(findDeviceSpec('Galaxy S24 Plus')?.uaModel, 'SM-S926B');
      expect(findDeviceSpec('Galaxy S24')?.uaModel, 'SM-S921B');
      expect(findDeviceSpec('Samsung Galaxy S23+')?.uaModel, 'SM-S916B');
    });

    test('merek non-Samsung: dengan atau tanpa nama merek', () {
      expect(findDeviceSpec('Redmi Note 12')?.uaModel, '23021RAAEG');
      expect(findDeviceSpec('Xiaomi Redmi Note 12')?.uaModel, '23021RAAEG');
      expect(findDeviceSpec('Xiaomi 13')?.uaModel, '2211133G');
      expect(findDeviceSpec('poco f5')?.uaModel, '23049PCD8G');
      expect(findDeviceSpec('OPPO A57')?.uaModel, 'CPH2387');
      expect(findDeviceSpec('vivo y36')?.uaModel, 'V2247');
      expect(findDeviceSpec('V2247')?.name, 'vivo Y36');
      expect(findDeviceSpec('Infinix Hot 30')?.uaModel, 'X6831');
    });

    test('Galaxy A-series dikenal lewat nama dan kode', () {
      expect(findDeviceSpec('Galaxy A54')?.uaModel, 'SM-A546E');
      expect(findDeviceSpec('SM-A546E')?.name, 'Galaxy A54');
      expect(findDeviceSpec('Samsung A15')?.uaModel, 'SM-A155F');
    });

    test('kDeviceBrands unik dan mencakup semua perangkat', () {
      expect(kDeviceBrands.toSet().length, kDeviceBrands.length);
      for (final d in kDeviceCatalog) {
        expect(kDeviceBrands, contains(d.brand), reason: d.name);
      }
      expect(kDeviceBrands, containsAll(['Google', 'Samsung', 'Redmi', 'OPPO']));
    });

    test('searchDeviceCatalog: kata, kode model, dan merek', () {
      expect(searchDeviceCatalog('').length, kDeviceCatalog.length);
      expect(searchDeviceCatalog('a54').map((d) => d.uaModel), ['SM-A546E']);
      expect(searchDeviceCatalog('sm-s918b').single.name, 'Galaxy S23 Ultra');
      expect(searchDeviceCatalog('GALAXY ULTRA').map((d) => d.name),
          containsAll(['Galaxy S24 Ultra', 'Galaxy S23 Ultra']));
      expect(searchDeviceCatalog('xyz-tidak-ada'), isEmpty);
      final redmi = searchDeviceCatalog('', brand: 'Redmi');
      expect(redmi, isNotEmpty);
      expect(redmi.every((d) => d.brand == 'Redmi'), isTrue);
      expect(searchDeviceCatalog('pixel', brand: 'Samsung'), isEmpty);
    });

    test('RAM pangkat dua (seperti deviceMemory Chrome)', () {
      for (final d in kDeviceCatalog) {
        expect([1, 2, 4, 8], contains(d.memoryGb), reason: d.name);
      }
    });
  });

  test('katalog konsisten: model unik, RAM maksimal 8, nilai wajar', () {
    final models = kDeviceCatalog.map((d) => d.uaModel).toList();
    expect(models.toSet().length, models.length);
    final names = kDeviceCatalog.map((d) => normalizeDeviceName(d.name));
    expect(names.toSet().length, kDeviceCatalog.length);
    for (final d in kDeviceCatalog) {
      expect(d.memoryGb, lessThanOrEqualTo(8), reason: d.name); // batas deviceMemory Chrome
      expect(d.cores, inInclusiveRange(2, 16), reason: d.name);
      expect(d.screenWidth, inInclusiveRange(320, 480), reason: d.name);
      expect(d.screenHeight, greaterThan(d.screenWidth), reason: d.name);
      expect(int.tryParse(d.androidVersion), isNotNull, reason: d.name);
    }
  });

  group('applyTo membawa spesifikasi katalog', () {
    test('Galaxy S23 Ultra: UA pakai kode model, layar/core/RAM ikut', () {
      final p = device('Galaxy S23 Ultra').applyTo(base.copyWith(
        screenWidth: 100, // nilai lama harus tertimpa
        cores: 2,
        memoryGb: 2,
      ));
      expect(p.deviceModel, 'SM-S918B');
      expect(p.effectiveUserAgent, contains('(Linux; Android 14; SM-S918B)'));
      expect(p.effectiveUserAgent, isNot(contains('Galaxy')));
      expect(p.screenWidth, 412);
      expect(p.screenHeight, 915);
      expect(p.cores, 8);
      expect(p.memoryGb, 8);
    });

    test('Galaxy S23: layar 360x780, bukan layar Ultra', () {
      final p = device('Galaxy S23').applyTo(base);
      expect(p.screenWidth, 360);
      expect(p.screenHeight, 780);
    });

    test('model tak dikenal: hanya nama; spesifikasi profil identitas utuh', () {
      final custom = base.copyWith(screenWidth: 390, cores: 6, memoryGb: 4);
      final p = device('Ponsel Saya X1').applyTo(custom);
      expect(p.deviceModel, 'Ponsel Saya X1');
      expect(p.screenWidth, 390);
      expect(p.cores, 6);
      expect(p.memoryGb, 4);
      expect(device('Ponsel Saya X1').spec, isNull);
    });

    test('profil belum lengkap: tidak ada yang berubah', () {
      const partial = DeviceProfile(name: 'Galaxy S23');
      expect(partial.applyTo(base).screenWidth, base.screenWidth);
    });

    test('sanitized tidak merusak nilai katalog', () {
      final p = device('Galaxy S23 Ultra').applyTo(base).sanitized();
      expect(p.deviceModel, 'SM-S918B');
      expect(p.screenWidth, 412);
    });
  });
}
