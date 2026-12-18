import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/app_info.dart';

AppInfoModel _a(String name, String pkg, {int? code}) =>
    AppInfoModel(name: name, packageName: pkg, versionCode: code);

void main() {
  final apps = [
    _a('Zeta', 'com.z.app', code: 5),
    _a('alpha', 'com.a.app', code: 9),
    _a('Chrome Beta', 'com.android.chrome.beta', code: 1),
    _a('Chrome', 'com.android.chrome', code: 3),
  ];

  test('urutan nama A-Z tidak peka huruf besar/kecil', () {
    final s = filterAndSortApps(apps, query: '', sort: AppSortMode.nama, favorites: {});
    expect(s.map((a) => a.name), ['alpha', 'Chrome', 'Chrome Beta', 'Zeta']);
  });

  test('urutan Z-A dan nama paket', () {
    final za = filterAndSortApps(apps, query: '', sort: AppSortMode.namaTerbalik, favorites: {});
    expect(za.first.name, 'Zeta');
    final pk = filterAndSortApps(apps, query: '', sort: AppSortMode.paket, favorites: {});
    expect(pk.first.packageName, 'com.a.app');
  });

  test('versi terbaru dulu, nama sebagai pemutus', () {
    final v = filterAndSortApps(apps, query: '', sort: AppSortMode.versiTerbaru, favorites: {});
    expect(v.map((a) => a.versionCode), [9, 5, 3, 1]);
  });

  test('favorit selalu di atas apa pun urutannya', () {
    final s = filterAndSortApps(apps,
        query: '', sort: AppSortMode.nama, favorites: {'com.z.app'});
    expect(s.first.packageName, 'com.z.app');
  });

  test('pencarian banyak kata: semua kata harus cocok', () {
    final s = filterAndSortApps(apps,
        query: '  chrome   BETA ', sort: AppSortMode.nama, favorites: {});
    expect(s.map((a) => a.packageName), ['com.android.chrome.beta']);
  });

  test('pencarian juga cocok dengan nama paket', () {
    final s = filterAndSortApps(apps, query: 'com.a.app', sort: AppSortMode.nama, favorites: {});
    expect(s.single.name, 'alpha');
  });

  test('label urutan terisi', () {
    for (final m in AppSortMode.values) {
      expect(m.label.isNotEmpty, isTrue);
    }
  });
}
