# Cek build dan uji di perangkat (v1.12.2)

Kode ini belum pernah dikompilasi di lingkungan pembuatnya. Lakukan berurutan.

## 1. Build di komputer
```
flutter pub get          # buat pubspec.lock lalu commit
flutter analyze          # galat/peringatan wajib nol; info boleh
flutter test             # test/network_diagnostics_test.dart, page_recorder_test.dart, offline_package_test.dart
flutter run              # ke HP
```
Titik yang paling mungkin bermasalah (urut): API `webview_flutter` di
`webview_ip_probe.dart`, `recorder_selftest.dart`, `page_recorder.dart`;
sintaks record Dart (`({String host, int port})`); versi `archive ^3.6.1`,
`path_provider`, `share_plus`.

## 2. Uji otomatis di HP
Pengaturan > **Uji perekam di perangkat ini**. Halaman uji lokal, tanpa internet.
Harus ✓ semua:
1. WebView tanpa tampilan memuat halaman uji  (gagal = diagnosa kebocoran proxy juga akan keliru)
2. Memasang kait fetch/XHR
3. Snapshot lewat channel pesan
4. Kait menangkap fetch dan XHR (2 permintaan, 2 isi JSON)
5. ZIP disusun dan ditulis

## 3. Uji manual di HP (tidak tercakup uji otomatis)
- WRT Web > buka halaman biasa > tombol rekam > Mulai > jelajah > stop > Simpan ZIP:
  lembar bagikan terbuka, ZIP bisa dibuka, `index.html` tampil benar offline.
- Ulangi dengan "Unduh semua aset" aktif: lihat `data/assets.json` (berhasil/gagal).
- Profil dengan proxy HTTP: aset terunduh dan IP di diagnosa berbeda dari IP perangkat.
- Profil dengan proxy SOCKS: unduh aset dilewati dengan pesan, ZIP tetap jadi.
- Saklar Fitur rekam (menu ⋮ dan Pengaturan): mati = tombol hilang.
- Diagnosa jaringan dengan proxy: bandingkan IP perangkat vs IP WebView.

Kirim keluaran `flutter analyze`/`flutter test` atau teks hasil uji yang gagal.
