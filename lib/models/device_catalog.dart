/// Katalog perangkat: nama yang diketik pengguna -> model yang tampil di
/// User-Agent + spesifikasi yang cocok (versi Android, ukuran layar CSS,
/// jumlah core, RAM).
///
/// Tujuannya konsistensi: situs membandingkan User-Agent dengan
/// `screen`, `hardwareConcurrency`, dan `deviceMemory`. "Galaxy S23 Ultra"
/// tidak pernah muncul di User-Agent Chrome asli (yang muncul kode model
/// `SM-S918B`), dan layar 412x915 bukan layar Galaxy S23.
///
/// Nilai di sini adalah nilai lazim, bukan hasil ukur perangkat Anda. Model
/// yang tidak ada di katalog tetap bisa dipakai: namanya dibersihkan apa
/// adanya dan spesifikasi memakai nilai profil identitas.
///
/// `deviceMemory` di Chrome dibulatkan ke pangkat dua dan maksimal 8, maka
/// [memoryGb] tidak pernah lebih dari 8.
class DeviceSpec {
  /// Merek untuk pengelompokan di pemilih katalog.
  final String brand;

  /// Nama pemasaran, tampil di UI.
  final String name;

  /// Yang masuk ke User-Agent (kode model Samsung, atau nama Pixel).
  final String uaModel;
  final String androidVersion;

  /// Ukuran layar dalam piksel CSS (bukan piksel fisik).
  final int screenWidth;
  final int screenHeight;
  final int cores;
  final int memoryGb;

  const DeviceSpec({
    required this.brand,
    required this.name,
    required this.uaModel,
    required this.androidVersion,
    required this.screenWidth,
    required this.screenHeight,
    required this.cores,
    required this.memoryGb,
  });

  /// Ringkasan satu baris untuk UI.
  String get summary =>
      'Android $androidVersion · layar $screenWidth×$screenHeight · '
      '$cores core · RAM $memoryGb GB';
}

const List<DeviceSpec> kDeviceCatalog = [
  // Google
  DeviceSpec(brand: 'Google', name: 'Pixel 9', uaModel: 'Pixel 9', androidVersion: '15',
      screenWidth: 412, screenHeight: 923, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Google', name: 'Pixel 8 Pro', uaModel: 'Pixel 8 Pro', androidVersion: '14',
      screenWidth: 448, screenHeight: 998, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Google', name: 'Pixel 8', uaModel: 'Pixel 8', androidVersion: '14',
      screenWidth: 412, screenHeight: 915, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Google', name: 'Pixel 8a', uaModel: 'Pixel 8a', androidVersion: '14',
      screenWidth: 412, screenHeight: 915, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Google', name: 'Pixel 7 Pro', uaModel: 'Pixel 7 Pro', androidVersion: '14',
      screenWidth: 412, screenHeight: 892, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Google', name: 'Pixel 7', uaModel: 'Pixel 7', androidVersion: '14',
      screenWidth: 412, screenHeight: 915, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Google', name: 'Pixel 7a', uaModel: 'Pixel 7a', androidVersion: '14',
      screenWidth: 412, screenHeight: 915, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Google', name: 'Pixel 6', uaModel: 'Pixel 6', androidVersion: '14',
      screenWidth: 412, screenHeight: 915, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Google', name: 'Pixel 6a', uaModel: 'Pixel 6a', androidVersion: '14',
      screenWidth: 412, screenHeight: 915, cores: 8, memoryGb: 4),
  // Samsung
  DeviceSpec(brand: 'Samsung', name: 'Galaxy S24 Ultra', uaModel: 'SM-S928B', androidVersion: '14',
      screenWidth: 412, screenHeight: 915, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy S24+', uaModel: 'SM-S926B', androidVersion: '14',
      screenWidth: 384, screenHeight: 832, cores: 10, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy S24', uaModel: 'SM-S921B', androidVersion: '14',
      screenWidth: 360, screenHeight: 780, cores: 10, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy S23 Ultra', uaModel: 'SM-S918B', androidVersion: '14',
      screenWidth: 412, screenHeight: 915, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy S23+', uaModel: 'SM-S916B', androidVersion: '14',
      screenWidth: 384, screenHeight: 832, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy S23', uaModel: 'SM-S911B', androidVersion: '14',
      screenWidth: 360, screenHeight: 780, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy S23 FE', uaModel: 'SM-S711B', androidVersion: '14',
      screenWidth: 360, screenHeight: 780, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy S22 Ultra', uaModel: 'SM-S908B', androidVersion: '14',
      screenWidth: 412, screenHeight: 915, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy S22', uaModel: 'SM-S901B', androidVersion: '14',
      screenWidth: 360, screenHeight: 780, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy A55', uaModel: 'SM-A556E', androidVersion: '14',
      screenWidth: 360, screenHeight: 800, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy A54', uaModel: 'SM-A546E', androidVersion: '14',
      screenWidth: 360, screenHeight: 800, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy A35', uaModel: 'SM-A356E', androidVersion: '14',
      screenWidth: 360, screenHeight: 800, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy A34', uaModel: 'SM-A346E', androidVersion: '14',
      screenWidth: 360, screenHeight: 800, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy A25', uaModel: 'SM-A256E', androidVersion: '14',
      screenWidth: 360, screenHeight: 800, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy A15', uaModel: 'SM-A155F', androidVersion: '14',
      screenWidth: 360, screenHeight: 800, cores: 8, memoryGb: 4),
  DeviceSpec(brand: 'Samsung', name: 'Galaxy A14', uaModel: 'SM-A145F', androidVersion: '13',
      screenWidth: 360, screenHeight: 800, cores: 8, memoryGb: 4),
  // Xiaomi
  DeviceSpec(brand: 'Xiaomi', name: 'Xiaomi 13', uaModel: '2211133G', androidVersion: '14',
      screenWidth: 393, screenHeight: 873, cores: 8, memoryGb: 8),
  // Redmi
  DeviceSpec(brand: 'Redmi', name: 'Redmi Note 12', uaModel: '23021RAAEG', androidVersion: '13',
      screenWidth: 393, screenHeight: 873, cores: 8, memoryGb: 4),
  DeviceSpec(brand: 'Redmi', name: 'Redmi Note 11', uaModel: '2201117TG', androidVersion: '12',
      screenWidth: 393, screenHeight: 873, cores: 8, memoryGb: 4),
  DeviceSpec(brand: 'Redmi', name: 'Redmi Note 10 Pro', uaModel: 'M2101K6G', androidVersion: '12',
      screenWidth: 393, screenHeight: 873, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'Redmi', name: 'Redmi 12', uaModel: '23053RN02A', androidVersion: '13',
      screenWidth: 393, screenHeight: 895, cores: 8, memoryGb: 4),
  DeviceSpec(brand: 'Redmi', name: 'Redmi 12C', uaModel: '22120RN86G', androidVersion: '13',
      screenWidth: 360, screenHeight: 825, cores: 8, memoryGb: 4),
  // POCO
  DeviceSpec(brand: 'POCO', name: 'POCO F5', uaModel: '23049PCD8G', androidVersion: '14',
      screenWidth: 393, screenHeight: 873, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'POCO', name: 'POCO X5 Pro 5G', uaModel: '22101320G', androidVersion: '13',
      screenWidth: 393, screenHeight: 873, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'POCO', name: 'POCO M5', uaModel: '22071219CG', androidVersion: '12',
      screenWidth: 393, screenHeight: 875, cores: 8, memoryGb: 4),
  // OPPO
  DeviceSpec(brand: 'OPPO', name: 'OPPO A57', uaModel: 'CPH2387', androidVersion: '12',
      screenWidth: 360, screenHeight: 806, cores: 8, memoryGb: 4),
  DeviceSpec(brand: 'OPPO', name: 'OPPO A38', uaModel: 'CPH2579', androidVersion: '13',
      screenWidth: 360, screenHeight: 806, cores: 8, memoryGb: 4),
  DeviceSpec(brand: 'OPPO', name: 'OPPO A17', uaModel: 'CPH2477', androidVersion: '12',
      screenWidth: 360, screenHeight: 806, cores: 8, memoryGb: 4),
  // vivo
  DeviceSpec(brand: 'vivo', name: 'vivo Y36', uaModel: 'V2247', androidVersion: '13',
      screenWidth: 393, screenHeight: 868, cores: 8, memoryGb: 8),
  DeviceSpec(brand: 'vivo', name: 'vivo Y22', uaModel: 'V2207', androidVersion: '12',
      screenWidth: 360, screenHeight: 800, cores: 8, memoryGb: 4),
  DeviceSpec(brand: 'vivo', name: 'vivo Y16', uaModel: 'V2204', androidVersion: '12',
      screenWidth: 360, screenHeight: 806, cores: 8, memoryGb: 4),
  // realme
  DeviceSpec(brand: 'realme', name: 'realme C53', uaModel: 'RMX3760', androidVersion: '13',
      screenWidth: 360, screenHeight: 800, cores: 8, memoryGb: 4),
  // Infinix
  DeviceSpec(brand: 'Infinix', name: 'Infinix Hot 30', uaModel: 'X6831', androidVersion: '13',
      screenWidth: 360, screenHeight: 806, cores: 8, memoryGb: 4),
  DeviceSpec(brand: 'Infinix', name: 'Infinix Smart 8', uaModel: 'X6525', androidVersion: '13',
      screenWidth: 360, screenHeight: 806, cores: 8, memoryGb: 4),
];

/// Merek yang ada di katalog, urut sesuai kemunculan di [kDeviceCatalog].
List<String> get kDeviceBrands {
  final out = <String>[];
  for (final d in kDeviceCatalog) {
    if (!out.contains(d.brand)) out.add(d.brand);
  }
  return out;
}

/// Huruf kecil + angka saja; "+" jadi "plus" supaya "S24+" tidak sama dengan
/// "S24".
String _alnum(String raw) => raw
    .toLowerCase()
    .replaceAll('+', 'plus')
    .replaceAll(RegExp(r'[^a-z0-9]'), '');

/// Huruf kecil, hanya huruf/angka, tanpa awalan merek ("Samsung", "Google",
/// "Galaxy"), supaya "Samsung Galaxy S23 Ultra", "Galaxy S23 Ultra", dan
/// "S23 Ultra" sama-sama cocok.
String normalizeDeviceName(String raw) {
  var t = _alnum(raw);
  const prefixes = ['samsung', 'google', 'galaxy'];
  var changed = true;
  while (changed) {
    changed = false;
    for (final p in prefixes) {
      if (t.startsWith(p) && t.length > p.length) {
        t = t.substring(p.length);
        changed = true;
      }
    }
  }
  return t;
}

/// Perangkat katalog yang cocok dengan [input] (nama pemasaran atau kode
/// model), atau null bila tidak dikenal.
DeviceSpec? findDeviceSpec(String input) {
  final key = normalizeDeviceName(input);
  if (key.isEmpty) return null;
  // "Xiaomi Redmi Note 12" -> "Redmi Note 12" (nama Redmi/POCO berdiri sendiri).
  final raw = _alnum(input);
  final noXiaomi = raw.startsWith('xiaomiredmi') || raw.startsWith('xiaomipoco')
      ? raw.substring('xiaomi'.length)
      : null;
  for (final d in kDeviceCatalog) {
    final nameKey = normalizeDeviceName(d.name);
    if (nameKey == key ||
        normalizeDeviceName(d.uaModel) == key ||
        // "Samsung Galaxy A54" sudah ditangani normalisasi; ini untuk
        // "OPPO A57" / "vivo Y36" yang ditulis dengan atau tanpa merek.
        _alnum(d.name) == raw ||
        _alnum('${d.brand} ${d.name}') == raw ||
        (noXiaomi != null && _alnum(d.name) == noXiaomi)) {
      return d;
    }
  }
  return null;
}

/// Cari di katalog: setiap kata di [query] harus ada di merek, nama, atau
/// kode model (tanpa membedakan huruf besar/kecil atau tanda baca). [brand]
/// membatasi ke satu merek. Query kosong -> semua perangkat (sesuai merek).
List<DeviceSpec> searchDeviceCatalog(String query, {String? brand}) {
  final tokens = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .map(_alnum)
      .where((t) => t.isNotEmpty)
      .toList();
  return [
    for (final d in kDeviceCatalog)
      if ((brand == null || d.brand == brand) &&
          (() {
            final hay = _alnum('${d.brand} ${d.name} ${d.uaModel}');
            return tokens.every(hay.contains);
          })())
        d,
  ];
}
