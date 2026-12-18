import 'dart:typed_data';

class AppInfoModel {
  final String name;
  final String packageName;
  final String? versionName;
  final int? versionCode;
  final Uint8List? icon;
  final bool isSystemApp;

  const AppInfoModel({
    required this.name,
    required this.packageName,
    this.versionName,
    this.versionCode,
    this.icon,
    this.isSystemApp = false,
  });

  @override
  String toString() => '$name ($packageName)';
}

/// Urutan daftar aplikasi di WRT Droid. Favorit selalu di atas, lalu urutan ini.
enum AppSortMode { nama, namaTerbalik, paket, versiTerbaru }

extension AppSortModeLabel on AppSortMode {
  String get label => switch (this) {
        AppSortMode.nama => 'Nama A–Z',
        AppSortMode.namaTerbalik => 'Nama Z–A',
        AppSortMode.paket => 'Nama paket',
        AppSortMode.versiTerbaru => 'Versi terbaru',
      };
}

/// Pencarian banyak kata: setiap kata harus ada di nama atau nama paket (tanpa
/// memperhatikan huruf besar/kecil), jadi "chrome beta" cocok dengan "Chrome Beta".
/// Hasil: favorit di atas, lalu sesuai [sort].
List<AppInfoModel> filterAndSortApps(
  List<AppInfoModel> apps, {
  required String query,
  required AppSortMode sort,
  required Set<String> favorites,
}) {
  final tokens = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  final list = [
    for (final a in apps)
      if (tokens.every((t) =>
          a.name.toLowerCase().contains(t) || a.packageName.toLowerCase().contains(t)))
        a,
  ];
  int byName(AppInfoModel a, AppInfoModel b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());
  int compare(AppInfoModel a, AppInfoModel b) => switch (sort) {
        AppSortMode.nama => byName(a, b),
        AppSortMode.namaTerbalik => byName(b, a),
        AppSortMode.paket => a.packageName.compareTo(b.packageName),
        AppSortMode.versiTerbaru => (b.versionCode ?? -1).compareTo(a.versionCode ?? -1) != 0
            ? (b.versionCode ?? -1).compareTo(a.versionCode ?? -1)
            : byName(a, b),
      };
  list.sort((a, b) {
    final af = favorites.contains(a.packageName);
    final bf = favorites.contains(b.packageName);
    if (af != bf) return af ? -1 : 1;
    return compare(a, b);
  });
  return list;
}
