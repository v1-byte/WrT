# Alur Operasional WRT Web dan WRT Droid

Dokumen ini membedakan dua produk agar pengguna memilih alat yang benar. **WRT Web** ditujukan untuk privasi sesi web pada browser/peramban web yang didukung. **WRT Droid** adalah aplikasi Android yang menjalankan halaman dalam WebView miliknya sendiri. Keduanya bukan satu tombol perlindungan universal.

> **Status kode saat ini:** ruang kerja yang tersedia berisi proyek Android WRT Droid saja. Sumber aplikasi WRT Web, ekstensi browser, server web, atau URL deployment WRT Web tidak ditemukan. Karena itu, bagian WRT Web di bawah merupakan alur produk yang disarankan, bukan instruksi menjalankan aplikasi Web yang sudah tersedia. Jangan memakai langkah ini sebagai klaim bahwa WRT Web sudah dapat dijalankan.

## Ringkasan: pilih produk yang sesuai

| Kebutuhan | Pilih | Cakupan nyata |
| --- | --- | --- |
| Membuka situs di sesi browser privat aplikasi Android ini | WRT Droid | WebView di dalam WRT Droid saja |
| Membuka web pada komputer atau ponsel melalui produk browser/web tersendiri | WRT Web | Belum dapat dijalankan dari sumber proyek yang tersedia; perlu proyek Web dan alamat layanannya |
| Mengubah IP sistem atau melindungi semua aplikasi Android | Bukan fitur WRT Droid saat ini | Perlu VPN/tunnel sistem yang benar-benar dikonfigurasi atau VPN eksternal |
| Menjalankan aplikasi Android lain | WRT Droid launcher | Hanya meluncurkan aplikasi secara normal; pengaturan privasi WRT tidak diterapkan ke APK lain |

## Alur WRT Web yang direkomendasikan

Alur ini adalah rancangan operasional untuk produk Web yang terpisah. Implementasinya baru dapat diverifikasi setelah source code WRT Web atau URL deployment disediakan.

1. **Buka alamat resmi WRT Web.** Pastikan alamat menggunakan HTTPS dan cocok dengan domain resmi yang diumumkan pemilik. Jangan masukkan kredensial atau endpoint proxy ke halaman yang tidak dikenal.
2. **Tinjau cakupan sesi.** Sebelum mulai, jelaskan browser dan data apa yang dipengaruhi—misalnya hanya tab/sesi WRT Web, bukan seluruh perangkat atau aplikasi lain. Jangan tampilkan status “terlindungi” jika yang diketahui hanya preferensi konfigurasi.
3. **Pilih preset awal.** Tampilkan preset Dasar yang aman dan mudah dipahami, serta pengaturan Lanjutan terpisah. Pilihan JavaScript, cookie, WebRTC, bahasa, zona waktu, User-Agent, dan proxy harus menjelaskan dampak dan kompatibilitasnya.
4. **Masukkan URL dan validasi.** Normalisasikan URL; terima hanya HTTP/HTTPS sesuai kebijakan produk, utamakan HTTPS, tolak kredensial yang ditanam di URL, dan jangan meneruskan skema berbahaya ke aplikasi luar tanpa persetujuan pengguna.
5. **Mulai sesi web.** Tampilkan indikator konfigurasi yang aktif, waktu mulai sesi, dan batasan. Jangan menyamakan perubahan User-Agent dengan pengubahan fingerprint TLS atau alamat IP.
6. **Periksa konektivitas secara terpisah.** Tes IP, DNS, WebRTC, atau proxy hanya boleh menyatakan apa yang benar-benar diukur. Beri tahu pengguna layanan pihak ketiga yang menerima permintaan tes dan data jaringan yang dapat terlihat olehnya.
7. **Akhiri sesi dengan kontrol yang jelas.** Sediakan tombol akhiri sesi dan pilihan menghapus cookies, storage, cache, riwayat, serta data form. Nyatakan data mana yang dihapus dan mana yang mungkin tetap tersimpan oleh situs atau sistem.
8. **Tampilkan hasil dan pemulihan.** Jika koneksi gagal, jelaskan penyebab yang diketahui dan tindakan berikutnya. Jangan diam-diam berpindah dari proxy ke koneksi langsung ketika kebijakan produk mengharuskan fail-closed.

### Kriteria WRT Web sebelum disebut siap

- Source code, pemilik domain, deployment, kebijakan privasi, serta daftar dependensi dan endpoint pihak ketiga tersedia.
- Uji URL invalid/non-HTTPS, redirect, skema eksternal, sertifikat TLS gagal, navigasi pop-up, unduhan, dan tautan yang dibagikan.
- Uji pembersihan sesi pada tab normal, penutupan aplikasi, crash, dan restart.
- Uji proxy gagal/terputus serta pastikan perilaku fallback eksplisit dan dapat dipahami.
- Verifikasi hasil di browser/perangkat sasaran. Label tes harus membedakan “konfigurasi”, “permintaan berhasil”, dan “tidak diuji”.

## Alur WRT Droid saat ini

### Jalur penggunaan sehari-hari

1. **Pasang dan buka aplikasi.** Pertama kali, tinjau Ringkasan Privasi dan pahami bahwa WRT Droid melindungi WebView internal saja. VPN sistem dan proteksi seluruh aplikasi tidak aktif.
2. **Tentukan kebutuhan sesi.** Untuk browsing biasa, gunakan pengaturan default/saran dasar dahulu. JavaScript aktif mempertahankan kompatibilitas tetapi dapat memperluas permukaan tracking. Pemblokiran WebRTC menunjukkan konfigurasi yang diterapkan, bukan jaminan kebocoran tertutup.
3. **Proxy opsional.** Bila menggunakan proxy, masukkan endpoint milik sendiri dalam format `host:port` atau `[IPv6]:port` pada Pengaturan Lanjutan. Jangan masukkan `http://`, username, atau password; aplikasi tidak menyediakan pengelolaan kredensial proxy.
4. **Masukkan alamat situs.** Pilih HTTPS bila tersedia. Aplikasi menolak URL yang tidak sesuai aturan HTTP(S) atau berisi username/password di URL. Domain tanpa skema dinormalisasi menjadi HTTPS.
5. **Jalankan di WebView WRT.** Ketuk **Jalankan**. Browser menyediakan alamat, kembali/maju, muat ulang, dan status sesi. Sertifikat TLS yang tidak valid dibatalkan; navigasi di luar aturan web, pop-up, mixed content, dan akses file lokal dibatasi. Jika proxy diterapkan tetapi gagal, aplikasi tidak meneruskan halaman melalui fallback langsung.
6. **Periksa diagnostik bila diperlukan.** IP langsung dan tes proxy adalah permintaan terpisah. Lookup DNS memakai resolver sistem Android dan tidak mengidentifikasi resolver atau membuktikan bebas DNS leak. Tes IPv6 membuka koneksi HTTPS ke endpoint IPv6-only `api6.ipify.org`; layanan itu menerima alamat IP publik. Masing-masing hanya membuktikan hasil request tersebut, bukan semua trafik WebView.
7. **Akhiri sesi.** Gunakan **Akhiri & hapus sesi** lalu konfirmasi. WRT menghapus cookie, cache, riwayat, data form, dan Web Storage yang dikelola WebView saat ditutup. Data yang sudah diterima situs/server atau tersimpan oleh sistem/jaringan tidak dapat dihapus oleh WRT. Uji kembali pada perangkat sasaran.
8. **Gunakan tautan eksternal bila sesuai.** Dari aplikasi lain pilih Bagikan/Buka dengan WRT Droid. Hanya halaman yang benar-benar dibuka di WebView WRT yang mengikuti pengaturan WRT; APK sumber tetap tidak berubah.

### Lokasi kustom sistem Android

WRT Droid dapat menerbitkan koordinat pilihan sebagai lokasi uji Android melalui test provider `GPS_PROVIDER`. Ini adalah mekanisme resmi untuk pengujian lokasi, bukan perubahan GNSS fisik. Android menyediakan pilihan **Select mock location app** di Opsi developer; pilih **WRT Droid** di sana sebelum mengaktifkan fiturnya. Nama/posisi menu dapat berbeda menurut pabrikan dan versi Android. [Panduan Opsi developer Android](https://developer.android.com/studio/debug/dev-options)

1. Ketuk **Buka Opsi developer**, lalu pilih WRT Droid sebagai aplikasi lokasi mock. Kembali ke WRT.
2. Masukkan latitude dari −90 hingga 90 dan longitude dari −180 hingga 180.
3. Ketuk **Aktifkan lokasi sistem** dan izinkan notifikasi yang dibutuhkan untuk status foreground service. Notifikasi persisten memiliki tindakan **Hentikan**.
4. Uji pada aplikasi yang memang berhak diuji. Aplikasi target tetap harus memiliki izin lokasinya sendiri dan membaca Android Location APIs.
5. Ketuk **Hentikan** untuk menonaktifkan dan melepas test provider.

Android mendokumentasikan `addTestProvider`, `setTestProviderEnabled`, dan `setTestProviderLocation` serta mensyaratkan mock-location app-op yang diizinkan. Lokasi framework dari test provider dapat dikenali dengan `Location.isMock()`. Karena itu aplikasi dapat menolak atau mengabaikan koordinat, memakai penyedia lain, atau membaca sinyal non-lokasi seperti IP; dukungan tidak dijamin untuk semua APK, Google/Fused Location, vendor Android, atau layanan web. [LocationManager](https://developer.android.com/reference/android/location/LocationManager) [Location.isMock](https://developer.android.com/reference/android/location/Location)

Untuk situs di WebView WRT, aktifkan provider dahulu, beri izin lokasi Android kepada WRT, lalu setujui permintaan lokasi dari origin HTTPS. Ketika provider berhenti atau izin Android tidak tersedia, WRT menonaktifkan geolokasi WebView dan menghapus izin lokasi origin yang tersimpan. APK lain tidak memerlukan izin lokasi WRT; setiap APK mengatur izin lokasinya sendiri.

Service menggunakan tipe foreground `specialUse` untuk tetap berjalan dengan pemberitahuan status. Android 14+ memerlukan permission tipe ini dan subtype pada manifest; deskripsi subtype akan ditinjau bila aplikasi diajukan ke Google Play. Deklarasi teknis bukan persetujuan kebijakan Play. [Persyaratan foreground service Android 14](https://developer.android.com/about/versions/14/changes/fgs-types-required)

Fitur ini belum dibangun atau diuji pada perangkat nyata dalam pekerjaan ini. Sebelum distribusi, uji koordinat yang diterima oleh aplikasi sasaran, tanda `isMock`, variasi pabrikan/Android, service saat aplikasi ditutup atau proses dihentikan, dan pelepasan provider saat berhenti/restart. Jangan mengklaim lokasi fisik nyata atau cakupan universal.

### Opsi Android yang bukan perlindungan web otomatis

- **Jadikan Home/launcher:** hanya mengganti layar beranda jika pengguna memilihnya. Tidak mengubah identitas atau trafik APK lain.
- **Ikon melayang:** hanya kontrol pintasan overlay. Izin overlay memberi aplikasi kemampuan tampil di atas layar lain; berikan hanya bila diperlukan dan matikan kembali setelah selesai.
- **Private DNS Android:** membuka halaman pengaturan sistem jika tersedia. Pilihan DNS dibuat oleh pengguna di Android dan bukan konfigurasi DNS khusus WRT.
- **Nama perangkat:** perubahan hanya melalui kontrol sistem/vendor. Alias profil WRT bukan nama perangkat.
- **IP publik:** ditentukan jaringan, operator, proxy, atau VPN; aplikasi tidak dapat menetapkan alamat IP arbitrer.

## Menjalankan dan membangun WRT Droid dari source

### Android Studio (disarankan)

1. Ekstrak arsip proyek dan buka folder `identity-shield` di Android Studio.
2. Pastikan Android SDK platform 35, Build Tools yang sesuai, dan JDK 17 tersedia; tunggu Gradle Sync selesai.
3. Jalankan tes unit melalui menu Gradle `app > Tasks > verification > testDebugUnitTest` atau perintah `gradle testDebugUnitTest` jika Gradle tersedia.
4. Bangun varian debug melalui **Build > Build APK(s)** atau `gradle assembleDebug`.
5. Pasang APK debug dari `app/build/outputs/apk/debug/app-debug.apk` pada perangkat/emulator uji Android 8.0 atau lebih baru.
6. Uji alur URL, perilaku WebView, proxy, izin overlay, tautan Bagikan, perubahan tema, dan pembersihan sesi. Gunakan perangkat uji dan situs yang berhak diuji.

Tidak ada Gradle Wrapper yang ditemukan di source saat panduan ini dibuat; perintah `gradle ...` membutuhkan instalasi Gradle di komputer. Build/sign release hanya dilakukan dengan keystore privat milik pemilik proyek. Jangan memasukkan keystore atau password ke ZIP/repository.

## Checklist mutu profesional sebelum distribusi

- **Kejelasan:** layar awal mengidentifikasi produk, cakupan perlindungan, status konfigurasi, dan status yang belum diuji.
- **Privasi:** tampilkan alasan setiap permission; overlay, cek IP pihak ketiga, dan proxy bersifat opsional dan dijelaskan.
- **Keamanan:** HTTPS diprioritaskan, URL tervalidasi, sertifikat bermasalah tidak dilewati, endpoint proxy divalidasi, dan kesalahan ditampilkan tanpa mengekspos rahasia.
- **Kegagalan aman:** uji jaringan terputus, proxy tidak tersedia, WebView tidak mendukung fitur, aplikasi ditutup paksa, serta pemulihan dari pengaturan rusak.
- **Kualitas rilis:** jalankan unit test dan instrumented test di CI, lakukan uji perangkat nyata, simpan catatan versi, kebijakan privasi publik, dan proses backup signing key.
- **Klaim produk:** jangan menyebut VPN, anonimitas total, perlindungan seluruh aplikasi, atau bebas kebocoran sebelum fungsi tersebut benar-benar tersedia dan pengujiannya memadai.

## Tahap berikutnya agar kedua produk dapat dijalankan

1. Sediakan repo/ZIP WRT Web yang sebenarnya atau tentukan bahwa WRT Web perlu dibuat sebagai produk baru.
2. Pilih model distribusi WRT Web: situs web, aplikasi browser, atau ekstensi; masing-masing memiliki batas keamanan dan cara pemasangan yang berbeda.
3. Tetapkan domain resmi, kebijakan data, endpoint layanan, metode proxy (jika ada), serta aturan penghapusan sesi.
4. Hubungkan dokumentasi WRT Web dan WRT Droid melalui halaman bantuan/QR hanya setelah alamat WRT Web nyata siap.
5. Uji tiap produk pada targetnya sendiri; jangan menganggap hasil uji WebView Android berlaku otomatis pada browser WRT Web.
