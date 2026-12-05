# WRT — Wireless Rooted Tool (Flutter) v1.17.0

## Fitur jaringan dan status implementasi
- **Setting jaringan** (Semua fitur → Setting jaringan, juga di layar Setting profil): pilih mode **Tanpa VPN** atau **VPN lokal**, pilih IP keluar dari katalog proxy (Daftar proxy, atau tambah manual), dan pilih DNS publik (Cloudflare, Google, Quad9, AdGuard, OpenDNS, CleanBrowsing, atau ketik sendiri)
  - Tanpa VPN: proxy hanya untuk WRT Web (semua skema proxy). DNS tidak bisa diatur per aplikasi; layar menyediakan nama host Private DNS untuk disalin ke pengaturan HP
  - **SOCKS5 + VPN lokal**: mesin tun2socks native Hev meneruskan rute IPv4 dan IPv6 perangkat melalui SOCKS5, termasuk kredensial dari penyimpanan aman. Server SOCKS5 harus mendukung UDP untuk aplikasi yang memakai UDP. Aplikasi WRT sendiri dikecualikan agar koneksi ke server proxy tidak berputar kembali ke VPN; WRT Web memakai proxy profilnya sendiri. ICMP/ping tidak diteruskan dan akses jaringan lokal mungkin tidak tersedia.
  - **Tanpa SOCKS5**: VPN lokal tetap pada jalur DNS IPv4 UDP/53 dan proxy HTTP sistem Android (10+) tanpa login. Hanya aplikasi yang mengikuti proxy sistem yang memakai IP proxy; aplikasi lain tetap memakai IP jaringan biasa. DNS lewat TCP/53 dan IPv6 tidak ditangani pada jalur DNS-only. Private DNS dengan nama host tertentu dapat memilih resolvernya sendiri. HTTPS dan proxy HTTP berlogin hanya berlaku di WRT Web.
  - WRT tidak membawa daftar proxy bawaan; alamat DNS di katalog adalah milik penyedia dan belum diuji dari aplikasi ini
  - Mesin tun2socks berasal dari [HevSocks5Tunnel](https://github.com/heiher/hev-socks5-tunnel), commit `5d7cbaaec87b63e55e2d8d85d029c26fa6776c35` (MIT); sumber dan lisensi ada di `android/app/src/main/jni/hev-socks5-tunnel/`. Gradle disiapkan untuk membangun native library pada ARMv7 dan ARM64.
  - Test pemilihan mode: `test/network_setup_test.dart`. Sumber native berhasil dikompilasi dengan `make` pada Linux, tetapi build APK Android, analisis Dart, dan tes Flutter belum dijalankan karena Flutter/Dart/Android NDK tidak tersedia. Sebelum distribusi, jalankan `flutter analyze`, `flutter test`, `flutter build apk`, lalu uji di perangkat nyata—terutama SOCKS5 berlogin, UDP proxy, IPv4/IPv6, start/stop, dan kebocoran IP.

by **frostbyte. Tech**

Satu APK, dua fitur di bilah bawah:
- **WRT Web**: tempel URL → Cari/Jalankan → profil + fingerprint di WebView
- **WRT Droid**: kolom APK → jalankan → Overlay / Lokasi custom

## Katalog HP diperluas (setelah v1.17.0)
- Katalog naik dari 7 ke **43 HP**: Google Pixel, Samsung Galaxy S dan A, Xiaomi, Redmi, POCO, OPPO, vivo, realme, Infinix. Tiap entri punya `brand`, kode model User-Agent, versi Android, layar CSS, core, dan RAM
- **Pemilih katalog** (`lib/widgets/device_picker_sheet.dart`): cari nama atau kode model, saring per merek, ketuk untuk memilih. Menggantikan chip horizontal di Setting profil; juga ada tombol **Isi dari katalog HP** di Edit profil identitas (mengisi model, Android, layar, core, RAM sekaligus)
- Setting profil menampilkan **kartu spesifikasi** langsung saat mengetik/memilih nama, dan di tampilan profil tersimpan. Nama di luar katalog diberi catatan bahwa spesifikasi memakai profil identitas
- Pencocokan nama: "S24+" dan "S24" tidak tertukar; "Xiaomi Redmi Note 12", "OPPO A57", dan kode model (`V2247`) cocok. API baru: `kDeviceBrands`, `searchDeviceCatalog()`
- **Catatan**: kode model dan ukuran layar adalah nilai lazim yang saya susun dari pengetahuan umum, belum diukur di perangkat asli. Cocokkan dengan HP sungguhan bila perlu presisi. Belum dijalankan di sandbox (tanpa Flutter SDK): jalankan `flutter analyze` dan `flutter test`

## Baru di v1.17.0 (profil lebih kuat untuk WRT Web dan WRT Droid)
- **Katalog perangkat** (`lib/models/device_catalog.dart`): nama yang diketik di Setting profil dicocokkan ke model katalog, lalu **User-Agent, versi Android, ukuran layar, core, dan RAM ikut cocok**. Sebelumnya hanya nama yang berubah, jadi "Galaxy S23 Ultra" tampil apa adanya di UA (Chrome asli memakai kode `SM-S918B`) sementara layar, core, dan RAM tetap nilai bawaan. Nama, kode model, dan awalan merek ("Samsung Galaxy S23 Ultra", "S23 Ultra", "SM-S918B") sama-sama cocok. Model di luar katalog tetap bisa dipakai: hanya nama yang berubah, spesifikasi tetap dari profil identitas. Isi katalog saat ini 7 model (Pixel 6/7/7a/8, Galaxy S22/S23/S23 Ultra); nilainya nilai lazim, **bukan hasil ukur perangkat Anda**, dan RAM dibatasi 8 GB seperti `deviceMemory` Chrome
- **Kekuatan profil** di layar Setting profil (`lib/services/profile_strength.dart`): cek model dikenal, koordinat ada, IP (proxy aktif / kunci IP + Penjaga IP), dan penerapan otomatis di WRT Droid. Tiap kekurangan disertai langkah perbaikannya, bukan hanya skor
- **Terapkan otomatis di WRT Droid** (saklar di Setting profil, default mati): sebelum membuka aplikasi dari daftar WRT Droid, profil diterapkan dan lokasi tiruan dipastikan aktif. Bila tidak aktif, WRT **bertanya dulu** (Batal / Buka tetap) karena aplikasi akan melihat lokasi asli. Bila lokasi tiruan sudah aktif di titik yang sama, tidak dimulai ulang dan riwayat sesi tidak menumpuk
- **Pilihan model** berupa chip di form Setting profil
- Test baru: `test/device_catalog_test.dart`, `test/profile_strength_test.dart`; `test/apply_profile_test.dart` bertambah. Belum dijalankan di sandbox (tanpa Flutter SDK): jalankan `flutter analyze` dan `flutter test` dulu

## Baru di v1.16.0 (Setting profil: satu tombol untuk semua)
- Tombol **Terapkan profil ke semua** di layar Setting profil dan di WRT Droid. Satu ketukan: lokasi profil jadi lokasi aktif WRT Web, **dan** lokasi tiruan GPS sistem dinyalakan/dipindah ke titik itu, sehingga WRT Droid dan aplikasi lain yang membaca GPS ikut melihatnya. Nama perangkat sudah otomatis jadi model di User-Agent WRT Web
- Setelah itu muncul **Hasil penerapan**: apa yang sudah berlaku, apa yang butuh tindakan (mis. memilih WRT sebagai aplikasi lokasi tiruan), dan apa yang tidak bisa dilakukan aplikasi biasa
- **Batas yang tetap ada** (ditampilkan apa adanya di laporan): nama/model HP dan email tidak bisa diganti untuk aplikasi lain (butuh root/Xposed); IP hanya bisa diubah proxy; APK berbasis HTML/hybrid yang memakai WebView-nya sendiri tidak bisa disuntik, jadi buka alamat situsnya di WRT Web; aplikasi yang mendeteksi lokasi tiruan tetap bisa menolaknya
- Kode: `lib/services/apply_profile.dart` (laporan, murni Dart), `AppState.applyDeviceProfileEverywhere()`, `lib/widgets/apply_profile_button.dart`. Test baru: `test/apply_profile_test.dart`. Belum dijalankan di sandbox (tanpa Flutter SDK): jalankan `flutter analyze` dan `flutter test` dulu

## Baru di v1.15.1 (tombol lebih mudah untuk pengguna awam)
- **Semua fitur** (ikon kotak-kotak di pojok kanan atas) menggantikan menu ⋮ yang tersembunyi: daftar tombol besar, dikelompokkan, tiap satu dengan penjelasan satu kalimat. Layar baru: `lib/screens/features_screen.dart`
- **Bantuan** (ikon tanda tanya): lembar "Cara pakai" tiga langkah sesuai mode yang terbuka (`lib/widgets/help_sheet.dart`)
- **WRT Web**: tombol "Tempel dari salinan" kini berupa tombol bertulisan (sebelumnya ikon kecil), "Jalankan" menjadi "Buka situs", ON/OFF menjadi Menyala/Mati, dan pesan galat memberi tahu apa yang harus dilakukan
- **WRT Droid**: "Overlay" dan "Lokasi" menjadi dua kartu besar bertulisan "Panel status melayang" dan "Lokasi tiruan" yang menyebut keadaannya (Menyala/Mati) dan apa yang terjadi bila diketuk. Petunjuk "Ketuk = buka · Tahan lama = pilihan lain"
- **Jendela web**: bilah bawah selalu terlihat (Kembali, Maju, Muat ulang, Salin alamat, Lainnya) sehingga tidak perlu membuka menu; menu diurutkan ulang dan tiap pilihan yang tidak jelas diberi keterangan
- **Konfirmasi sebelum menghapus** untuk hapus cookie/cache, proxy, profil, dan peta tersimpan. Hapus profil kini punya tombol sendiri (sebelumnya hanya tekan-tahan)
- **Tombol bertulisan**: Kopilot menjadi "Tanya AI", tombol tambah profil/proxy bertulisan, tombol ikon yang belum punya tooltip kini punya
- **Bahasa sehari-hari** di Pengaturan, Persiapan ponsel, Lokasi, dan panduan awal (mis. "mock GPS" → "lokasi tiruan", "Ekspor/Impor JSON" → "Cadangkan/Pulihkan profil"). Beberapa layar diganti nama agar sama dengan tombol yang membukanya: Skor kebocoran → **Cek keamanan**, Ceklis kesiapan → **Persiapan ponsel**, Manajer Proxy → **Daftar proxy**, Audit privasi → **Uji privasi**, Riwayat URL → **Riwayat situs**
- Tema: tinggi tombol 52 dp dengan teks 16, tombol ikon minimal 48 dp, tombol segmen minimal 48 dp
- Tidak ada dependensi, izin, atau logika baru

## Baru di v1.15.0
- **Skor kebocoran** (Semua fitur → Cek keamanan): satu tombol memeriksa IP, DNS, WebRTC, zona waktu, bahasa, dan geolokasi sebagaimana dilihat situs di WRT Web (profil, lokasi, proxy aktif), lalu memberi skor 0–100, nilai A–E, saran, dan laporan yang bisa dibagikan (IP disamarkan, tanpa koordinat). IP asli atau WebRTC yang bocor membatasi skor (maks. 40 / 60). DNS dinilai dari konfigurasi (proxy / Private DNS), bukan uji resolver aktif
- **Koneksi kecil ditutup**: pencarian tempat (Nominatim) dan tile peta kini mengikuti proxy profil (Pengaturan → Koneksi kecil). Proxy HTTP lewat `HttpClient`, SOCKS5 / https lewat WebView untuk teks. Profil menuntut proxy tetapi tidak ada yang bekerja: dibatalkan, tidak jatuh ke langsung. **Cache tile offline** (maks. 80 MB) juga tersedia; tile SOCKS5 hanya dari cache
- **Kendali cepat**: Quick Settings Tile "Lokasi WRT" (on/off di titik terakhir), notifikasi tetap dengan titik aktif dan tombol Stop, dan **Ceklis kesiapan** (Opsi pengembang, app lokasi tiruan, notifikasi, pengecualian baterai, izin opsional) yang tampil sekali di awal dan bisa dibuka dari menu
- **Kunci aplikasi** (biometrik / PIN perangkat, jeda kunci ulang, FLAG_SECURE untuk aplikasi terbaru dan tangkapan layar). `MainActivity` kini `FlutterFragmentActivity` dan tema Android memakai AppCompat (syarat `local_auth`)
- **Riwayat sesi lokal**: IP disamarkan, lokasi dibulatkan ±1 km, skema proxy, dan hasil pemeriksaan per sesi (WRT Web, lokasi tiruan, Skor kebocoran). Ekspor JSON / CSV, bisa dimatikan
- **Poles UI**: tema dan jarak terpusat (`lib/theme/app_theme.dart`), tata letak tablet (NavigationRail, isi dibatasi lebarnya, semua orientasi di tablet), label aksesibilitas, dan tes golden layar utama (`test/golden`, acuan dibuat otomatis pada eksekusi pertama)
- **Pembaruan dari GitHub Releases** (Pengaturan → Pembaruan): cek rilis lewat rute proxy, unduh, verifikasi SHA-256, lalu buka pemasang sistem. Tanpa hash = tidak dipasang. Ganti `kGithubRepo` di `lib/utils/app_version.dart`
- Dependensi baru: `local_auth`, `http`, `crypto`. Izin baru: `USE_BIOMETRIC`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`
- Test baru: leak_check, leak_probe, net_route, tile_cache, readiness, app_lock, session_history, a11y, golden

## Baru di v1.13.3 (layar Lokasi lebih lengkap dan aktual)
- **Kartu "Kesiapan & kecocokan"** di layar Lokasi: status WRT Web, status GPS sistem, **jam setempat titik target yang berjalan langsung** (zona IANA, singkatan, UTC±), dan cek **IP keluar vs lokasi** (tombol Periksa IP; lewat proxy profil aktif bila ada)
- **Status GPS sistem tepat**: WRT kini tahu apakah ia sudah dipilih sebagai aplikasi lokasi tiruan (AppOps `mock_location`), jadi pesannya spesifik ("belum dipilih" vs "siap, tekan Gunakan lagi") dengan tombol langsung ke Opsi pengembang. Status diperbarui tiap 4 detik selagi layar terbuka
- Koordinat: tombol **Salin** dan tampilan **derajat-menit-detik**
- **Preset akurasi** (GPS bagus ±5, luar ruangan ±10, dalam ruangan ±25, jaringan seluler ±60 m) di Pengaturan lanjutan
- Test baru: `test/geo_format_test.dart`

## Baru di v1.13.2 (IP dan lokasi lebih kuat)
**IP**
- **Penjaga IP** (Pengaturan, aktif secara bawaan): sebelum halaman dimuat, IP keluar diukur lewat WebView. Gagal tertutup, halaman diblokir bila: proxy mati / tidak bisa diukur, proxy tidak mengubah IP (IP sama dengan IP asli), atau IP keluar tidak sama dengan **IP kunci**. Layar blokir punya tombol **Coba lagi**
- **IP kunci**: bila *IP perangkat* di Setting profil adalah IP **publik**, ia dipakai sebagai kunci (IP pribadi seperti 192.168.x.x tetap hanya catatan). Dengan kunci cukup satu pengukuran; tanpa kunci, proxy dibandingkan dengan IP langsung
- Peringatan bila lokasi yang dipakai tidak cocok dengan negara IP keluar (pasti hanya untuk Indonesia vs bukan Indonesia)
**Lokasi**
- **Zona waktu mengikuti lokasi**: dicari dari koordinat (Open-Meteo lewat WebView, jadi lewat proxy; cadangan offline WIB/WITA/WIT). Offset dihitung dari zona IANA lewat `Intl` sehingga **DST ikut benar** (sebelumnya tabel 6 zona tetap, lainnya jatuh ke UTC+7). `getTimezoneOffset`, `getHours/getDate/...`, `toString`, `toLocale*String`, dan `Intl.DateTimeFormat` konsisten
- **Geolokasi web lebih wajar**: posisi bergeser beberapa meter tiap pembacaan (sebelumnya koordinat identik tiap 5 detik), akurasi bervariasi, bentuk objek mirip aslinya (`GeolocationPosition`, `toJSON`), `watchPosition` berjeda acak dan `clearWatch` benar-benar berhenti
- **Izin lokasi native WebView ditolak** saat lokasi custom aktif: iframe lintas-asal yang tidak tersentuh skrip tidak bisa membaca posisi asli
- **Mock GPS**: pergeseran acak + akurasi bervariasi, dan provider `FUSED` ikut diisi (Android 12+)
- Test baru: `test/ip_guard_test.dart`; `fingerprint_script_test.dart` bertambah
- Dependensi baru: `webview_flutter_android` (untuk menolak izin lokasi native)

**Batas yang tetap ada**: skrip JS tidak masuk ke iframe, dan `webview_flutter` tidak punya skrip-sebelum-dokumen, jadi skrip yang berjalan sangat awal masih bisa membaca nilai asli. Kait WebRTC juga bagian dari batas ini; blokir penuh butuh `addDocumentStartJavaScript` native. `setHours()`/`new Date(y,m,d)` tetap memakai zona perangkat. Pengukuran IP memakai cloudflare.com dan zona waktu memakai api.open-meteo.com (pihak ketiga, lewat proxy bila ada). Pencarian nama tempat (Nominatim) di Setting profil, layar Lokasi, dan geokode balik ikut rute proxy profil (koneksi kecil); tanpa rute, permintaannya ditolak, tidak dikirim langsung.

## Baru di v1.13.1 (profil terbaca di setiap situs)
- Bila **Setting profil** lengkap (nama, IP, lokasi, email), nama perangkat dan lokasinya dipakai di **semua** halaman yang dibuka lewat WebView (WRT Web, Riwayat, Audit, Diagnosa)
- Profil kini disuntik **sedini mungkin**: saat halaman mulai dimuat, beberapa kali selama progres, dan saat selesai (sebelumnya hanya saat selesai, sehingga skrip situs yang jalan lebih awal membaca nilai asli). Skrip idempoten
- Baru: `navigator.userAgentData` (Client Hints) ikut disamarkan, termasuk `model` lewat `getHighEntropyValues`
- Mode desktop: JavaScript kini melaporkan UA desktop yang sama dengan header HTTP (sebelumnya bentrok dengan UA ponsel)
- Subjudul WebView menampilkan model perangkat profil yang aktif
- Batas yang tidak bisa dilewati: **IP** hanya berubah lewat proxy, **email** tidak bisa dibaca situs dari app. Skrip tidak masuk ke iframe, dan `webview_flutter` tidak punya API skrip-sebelum-dokumen
- Test baru: `test/fingerprint_script_test.dart`

## Baru di v1.12.8 (menambah Info sesi dari v1.12.7)
- **Info sesi** di WebView (menu Lainnya → Lihat data yang terbaca situs): panel dua bagian
  1. **ID dan identitas dari URL**: parameter `ot`, `ops`, `ao`, `or`, `__hv`, `__sv` (+ parameter lain) diurai dari URL halaman saat ini. Nilai disamarkan secara bawaan, ikon mata untuk menampilkan, ikon salin untuk menyalin. Arti tiap parameter hanya dugaan dari nama
  2. **Identitas browser dan perangkat yang mungkin terbaca**: tabel Identitas / Sumber (Cookie ID, Session ID, Local Storage ID, WebView ID, User-Agent, Android ID, Advertising ID, IP, Browser Fingerprint, Canvas/WebGL, Screen, Account ID, Player ID, Server-side Device ID) dengan status (Terbaca halaman / Kemungkinan / Tidak terbaca halaman / Hanya server) dan catatan apa yang diubah WRT
- Pembacaan hanya baca: nama cookie dan nama kunci storage (bukan isinya); tidak ada yang disimpan. "Salin laporan" menyamarkan token dan membuang query
- Tombol **Hapus cookie, cache & storage** di panel yang sama
- WebGL (vendor/renderer GPU) belum disamarkan WRT; panel menampilkannya apa adanya
- **Model perangkat** dan **Versi Android** di editor profil: User-Agent disusun otomatis (`Mozilla/5.0 (Linux; Android 14; SM-S918B) ... Chrome/121 ...`). Kolom User-Agent manual tetap ada dan menimpa. Model dibersihkan dari `; ( )` agar UA tidak rusak. Nama perangkat di sini hanya mengubah yang dibaca situs, bukan nama perangkat di sistem Android
- Kartu **IP keluar / Proxy** di layar WRT Web: atur proxy profil aktif lalu **Cek IP**, yang membandingkan IP tanpa proxy dengan IP lewat proxy (diukur lewat WebView, seperti halaman web). IP tidak bisa diketik bebas karena server melihatnya dari koneksi; hanya proxy yang mengubahnya
- Test baru: `test/session_info_test.dart`, `test/identity_profile_test.dart`

## v1.12.6
- **Tombol seragam dan lebih sedikit** di seluruh app: tema tunggal (tinggi 48, sudut 12, huruf tebal sedang) untuk tombol Filled/Outlined/Text, chip, dan snackbar
- Layar utama: ikon Lokasi/Riwayat/Audit digabung ke satu menu ⋮, Pengaturan tetap satu ikon
- WRT Web: satu tombol **Jalankan** (tombol Paste jadi ikon tempel di kolom URL; tombol ganda dihapus)
- WebView: panah mundur/maju dihapus dari bilah atas (mundur lewat tombol Back sistem, maju lewat menu ⋮)
- WRT Droid: ikon muat ulang status dihapus; Diagnosa jaringan: Salin laporan / Tanya Kopilot masuk menu ⋮

## v1.12.5
- Layar Lokasi disederhanakan untuk pengguna awam: **cari / ketuk peta → satu tombol "Gunakan lokasi ini"** (+ "Kembali ke lokasi asli" bila aktif). Di peta hanya ada satu tombol (Lokasi saya) dan petunjuk "Ketuk peta untuk memilih lokasi"
- Koordinat manual, akurasi, nama, lokasi tersimpan, kota cepat, overlay, dan pintasan pengaturan dipindah ke **Pengaturan lanjutan** (tertutup secara bawaan)

## v1.12.4
- Tombol **Lokasi saya** di peta (izin lokasi diminta saat diketuk) dan kartu **Lokasi saat ini**
- Setelah **Gunakan sebagai lokasi saya**, lokasi itu otomatis menjadi "lokasi saat ini": ikon biru pindah ke sana, peta memusat, kartu dan jarak ke target mengikutinya

## v1.12.3
- **Lokasi custom memakai peta Indonesia asli** (OpenStreetMap lewat `flutter_map`), menggantikan peta grid: awal tampilan seluruh kepulauan, geser/cubit/zoom, ketuk untuk menentukan **target lokasi** (pin merah + lingkaran akurasi)
- Kartu **Target lokasi**: nama tempat + provinsi (geokode balik Nominatim), koordinat 6 desimal (bisa disalin), jarak dari lokasi aktif, peringatan bila di luar Indonesia
- Pencarian tempat dengan saklar "Cari hanya di Indonesia"; preset kota bertambah (Banda Aceh sampai Jayapura)
- Test baru: `test/location_service_test.dart`

## v1.9.1
- **Diagnosa jaringan** di panel Kopilot (tab di atas obrolan, tidak butuh API key):
  - Uji latensi (DNS + sambung + respons pertama, 3 percobaan) ke gstatic, Cloudflare, OpenRouter
  - Cek IP publik perangkat (Cloudflare, cadangan ipify) — koneksi langsung, bukan lewat proxy WebView
  - **Log galat WebView** (galat halaman dan sub-resource, URL tanpa query, hanya di memori)
  - Temuan otomatis + **tombol perbaikan**: buka pengaturan jaringan/Private DNS, lepas proxy profil, hapus cookie & cache, cek IP di WebView (lewat proxy profil), hapus log, uji ulang
  - Salin laporan, atau "Tanya Kopilot" (IP disamarkan, tanpa URL/proxy)
- Native: `webViewInfo` (versi WebView + dukungan proxy) dan `openNetworkSettings`

## v1.9
- **Kopilot AI (OpenRouter)**: tombol melayang di layar utama membuka obrolan streaming. Isi API key dan model di Pengaturan → Kopilot AI. Saklar on/off di sana menyembunyikan tombolnya. Riwayat obrolan hanya di memori

## v1.8
- **Proxy profil sekarang benar-benar berlaku** di WebView (androidx.webkit ProxyController). Jika WebView perangkat tidak mendukung, halaman tidak dimuat agar IP asli tidak bocor
- **Share / buka tautan**: URL dari menu Share atau tautan http(s) yang dibuka dengan WRT otomatis masuk ke kolom WRT Web (sebelumnya intent filter ada tetapi tidak terhubung)
- **Overlay kini foreground service** (tidak dimatikan sistem saat app di latar belakang), dengan notifikasi dan tombol Tutup
- Logo WRT dipakai di notifikasi (mock location & overlay) dan di panel overlay (tema hitam-putih)
- Pengaturan baru **Animasi pembuka**: Auto / Penuh / Singkat / Mati
- WebView: tombol Back sistem kembali ke halaman sebelumnya dulu, urutan UA → muat URL diperbaiki, galat sub-resource tidak lagi menampilkan "Error memuat halaman", navigasi utama ke skema selain http/https diblokir, setState aman setelah layar ditutup
- Butuh Flutter >= 3.27

## v1.7
- Ikon launcher (adaptive + legacy), logo dalam app, animasi pramuat engine, scaffold Android lengkap, signing via `android/key.properties`

## Build
```bash
cd wrt_flutter
flutter create . --platforms=android   # hanya jika ingin menambah gradle wrapper (gradlew)
flutter pub get
flutter run
flutter build apk --release
```

### Signing release (opsional)
Buat `android/key.properties`:
```
storePassword=...
keyPassword=...
keyAlias=...
storeFile=/path/ke/keystore.jks
```


## v1.14.0 — Skenario, proxy matang, skrip dokumen-awal

- **Skenario** (menu ⋮ → Skenario): satu ketukan menerapkan lokasi, zona waktu, bahasa, proxy, dan akurasi. Bahasa diturunkan dari zona waktu (`locale_map.dart`), bukan lagi diisi terpisah.
- **Manajer Proxy** (menu ⋮ → Manajer Proxy): http/https/socks5, login user:pass (disimpan di `flutter_secure_storage`, tidak ikut ekspor profil), tes TCP + muat lewat proxy, urutan = prioritas cadangan, failover otomatis yang tetap gagal tertutup.
- **Skrip dokumen-awal**: WebView kini `flutter_inappwebview`; fingerprint, geolokasi, dan jembatan perekam dipasang sebagai `UserScript` `AT_DOCUMENT_START` untuk semua frame (`forMainFrameOnly: false`). Bila WebView tidak mendukung `DOCUMENT_START_SCRIPT`, jatuh ke injeksi saat halaman mulai (cara lama).
- Catatan: minSdk dinaikkan ke 23 (syarat `flutter_secure_storage`). Web Worker/Service Worker tidak tercakup skrip.
