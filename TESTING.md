# Cek build dan uji di perangkat (v1.13.0)

Kode ini belum pernah dikompilasi di lingkungan pembuatnya. Lakukan berurutan.

## 1. Build di komputer
```
flutter pub get          # buat pubspec.lock lalu commit
flutter analyze          # galat/peringatan wajib nol; info boleh
flutter test             # test/network_diagnostics_test.dart, page_recorder_test.dart, offline_package_test.dart, location_service_test.dart, device_profile_test.dart
flutter run              # ke HP
```
Titik yang paling mungkin bermasalah (urut): API `webview_flutter` di
`webview_ip_probe.dart`, `recorder_selftest.dart`, `page_recorder.dart`;
sintaks record Dart (`({String host, int port})`); versi `archive ^3.6.1`,
`path_provider`, `share_plus`, `flutter_map ^7` (peta lokasi: `MapOptions`, `CameraFit`, `RichAttributionWidget`).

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

- WRT Web > buka halaman dengan query (mis. `https://example.com/?ot=abc123456789&ops=xyz`) > menu ⋮ > **Info sesi**:
  - Bagian 1: `ot` dan `ops` terisi dan disamarkan; ikon mata menampilkan nilai penuh, ikon salin menyalin; `ao`, `or`, `__hv`, `__sv` tertulis "tidak ada di URL"
  - Bagian 2: 14 baris; User-Agent, layar, bahasa sesuai profil; Android ID dan Advertising ID "Tidak terbaca halaman"; WebGL menampilkan GPU asli
  - Salin laporan: tempel di catatan, token samar dan tanpa query
  - Profil dengan JavaScript mati: muncul catatan, nilai tidak dibaca
  - "Hapus cookie, cache & storage": panel tertutup, halaman dimuat ulang, jumlah cookie di Info sesi berikutnya turun
- Pengaturan > edit profil: isi **Model perangkat** `Pixel 8`, versi `14`, kosongkan User-Agent manual > simpan > WRT Web > buka halaman uji (mis. browserleaks.com/js): User-Agent memuat `Android 14; Pixel 8`. Isi User-Agent manual: UA manual yang dipakai
- WRT Web > kartu **IP keluar / Proxy**: kosong > Cek IP = hanya "IP tanpa proxy". Isi proxy HTTP yang hidup > Cek IP = dua IP berbeda dan "IP berubah". Proxy mati = "Proxy tidak bisa dipakai". Format salah = pesan format. Simpan lalu buka profil lain: kolom ikut berganti
- Tombol: layar utama hanya ikon Pengaturan + menu ⋮ (Lokasi & Overlay, Riwayat, Audit); WRT Web hanya satu tombol Jalankan; WebView: Back sistem mundur halaman, "Halaman berikutnya" ada di menu ⋮ bila bisa maju; Diagnosa: menu ⋮ muncul setelah ada hasil.
- WRT Droid > Lokasi custom > peta:
  - Peta OpenStreetMap tampil, awal memuat seluruh Indonesia; petunjuk "Ketuk peta..." hilang setelah memilih titik.
  - Ketuk peta: pin merah pindah, koordinat di pojok peta dan kartu "Target lokasi" berubah, nama tempat + provinsi muncul beberapa detik kemudian.
  - Geser/cubit peta tidak menggulung halaman; di luar peta halaman bisa digulung.
  - Cari "Monas Jakarta" (saklar "Cari hanya di Indonesia" ada di Pengaturan lanjutan), pilih hasil: peta zoom ke sana.
  - Setelah "Gunakan lokasi ini": ikon biru = lokasi aktif, garis ke target, jarak tampil.
  - "Lokasi saya" tanpa lokasi tiruan: izin lokasi muncul, ikon biru di posisi GPS asli. Setelah "Gunakan", ikon biru pindah ke lokasi yang diterapkan dan kartu "Lokasi saat ini" berubah. Setelah "Stop", ketuk "Lokasi saya" lagi untuk posisi asli.
  - Mode pesawat: peta kosong/abu-abu tapi koordinat, tempel, dan tombol Gunakan tetap jalan.

Kirim keluaran `flutter analyze`/`flutter test` atau teks hasil uji yang gagal.

## 4. Setting profil (v1.13.0)
Menu titik tiga > **Setting profil**: isi nama, IP, lokasi, dan email perangkat (login Chrome) > Simpan > profil tampil, beserta daftar apa yang terbaca situs. Tutup dan buka ulang app: profil langsung tampil.

Uji di HP (profil lengkap + internet menyala):
- Lokasi diisi nama tempat (mis. `Jakarta`): setelah Simpan harus muncul "situs menerima posisi ...".
- WRT Web > buka https://browserleaks.com/geo : posisi = lokasi profil.
- Buka https://httpbin.org/user-agent : model di User-Agent = nama perangkat profil (UA manual di profil identitas diabaikan saat Setting profil lengkap).
- IP di situs tetap IP jaringan aktif (atau IP proxy bila proxy diisi). Email tidak dikirim ke situs.
- Offline saat Simpan: lokasi tidak punya koordinat; layar menunjukkan peringatan. Isi `lat, lng` agar tanpa internet.

## 5. IP dan lokasi (v1.13.2)
Titik yang paling mungkin gagal dikompilasi: `AndroidWebViewController.setGeolocationPermissionsPromptCallbacks` dan `GeolocationPermissionsResponse` di `webview_screen.dart` (sesuaikan nama/versi `webview_flutter_android` bila `flutter analyze` menolak); di Kotlin, `LocationManager.FUSED_PROVIDER` (butuh compileSdk 31+).

Uji di HP:
- Pengaturan > **Penjaga IP** nyala. Profil dengan proxy HTTP yang hidup: buka situs, judul sempat "Memeriksa IP…", lalu halaman dimuat. IP di https://browserleaks.com/ip = IP proxy.
- Proxy dimatikan/diganti salah: halaman **diblokir** dengan alasan, tombol **Coba lagi** muncul. Proxy yang IP-nya sama dengan IP asli: diblokir "Proxy tidak mengubah IP".
- Setting profil: *IP perangkat* diisi IP publik proxy (IP kunci). Cocok = dimuat. Diisi IP lain = diblokir "berbeda dari IP kunci". Diisi 192.168.x.x = tidak ada kunci. Layar profil menampilkan baris "Kunci IP" hanya untuk IP publik.
- Penjaga IP dimatikan: perilaku lama (tanpa pengukuran).
- Lokasi `New York` di Setting profil, buka https://browserleaks.com/geo dan https://browserleaks.com/javascript: zona waktu `America/New_York`, offset 300 (240 saat DST), jam lokal sesuai New York; posisi bergeser beberapa meter bila halaman dimuat ulang / watchPosition.
- Lokasi di Indonesia tetapi IP keluar negara lain: snackbar peringatan.
- Mock GPS (WRT Droid > Lokasi custom): di aplikasi peta lain titik biru bergeser beberapa meter, tidak diam kaku.
- Offline saat membuka WRT Web dengan lokasi di Indonesia: zona waktu tetap benar lewat cadangan WIB/WITA/WIT.

## 6. Layar Lokasi (v1.13.3)
- Buka Lokasi custom, pilih titik di Jakarta lalu geser ke Bali dan Papua: kartu "Jam setempat" berganti WIB, WITA, WIT dan jamnya berjalan tiap detik. Pilih New York: zona `America/New_York`, UTC−5 / −4 (DST) sesuai tanggal.
- Matikan internet: titik di Indonesia tetap menampilkan zona (cadangan offline); di luar Indonesia tampil "Tidak diketahui".
- Tekan "Gunakan lokasi ini" tanpa memilih WRT di Opsi pengembang: baris GPS sistem merah "belum dipilih" dengan tombol; pilih WRT lalu kembali, dalam ≤4 detik berubah menjadi "sudah dipilih", tekan Gunakan lagi lalu "Mock GPS berjalan".
- "Periksa IP": tanpa proxy memakai IP jaringan aktif; dengan proxy di profil aktif memakai proxy itu. Lokasi Indonesia + IP asing menampilkan peringatan.
- Salin koordinat mengisi clipboard `lat, lng`; preset akurasi menggeser slider.
- Titik kompilasi yang mungkin perlu penyesuaian: `unsafeCheckOpNoThrow` (API 29+) di Kotlin dan `FontFeature` di `location_insight_card.dart`.

