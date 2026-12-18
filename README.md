## Baru: EME membaca arah sinyal WiFi, kompas, dan titik posisi sumber + logo EME (belum dikompilasi)

- **Logo.** Logo EME "Signal Finder System" menggantikan lencana teks "EME" di kartu pintu masuk kolom W Engine dan tampil di header peta. Karena logo berwarna putih dengan aksen cyan, ia selalu diletakkan di atas lencana gelap (`emeLogoView` di `BrandViews.kt`) supaya terbaca di tema terang dan gelap. Aset: `res/drawable-nodpi/eme_logo.png` (480 px), asli di `design/original/eme-logo.png`.
- **Alur.** Di peta EME ketuk **🧭 Arah sinyal WiFi** (baris di bawah Mulai ukur). Panel kompas terbuka di atas peta. Butuh izin lokasi presisi (Android mewajibkannya untuk membaca daftar WiFi) dan WiFi menyala.
- **Kompas.** Mawar kompas berputar mengikuti arah HP (sensor rotasi, dikoreksi ke utara sejati bila GPS ada). Cincin luar diwarnai per sektor 30° menurut kuat sinyal, jarum cyan menunjuk arah perkiraan sumber, teks menyebut "putar N° ke kanan/kiri".
- **Dua mode, dan batasnya.** HP tidak punya antena berarah, jadi arah tidak dibaca langsung dari gelombang:
  - **Putar 360°** (tanpa GPS, jalan di dalam gedung): HP dipegang di depan dada lalu diputar pelan. Menghadap router sinyal paling kuat, membelakangi tubuh menghalangi dan sinyal turun. Perkiraan arah = sektor terkuat (rata-rata daya, bukan dB). Selisih antar-arah hanya beberapa dB, jadi keyakinan maksimal "sedang"; hasil bisa terbalik bila penghalang utamanya dinding, bukan tubuh.
  - **Jalan (GPS)**: tiap sampel menyimpan posisi dan RSSI; posisi sumber dicari dengan model redaman `RSSI = A − 27·log10(d)` (A bebas). Jalur harus berkelok; jalur lurus menghasilkan dua posisi cermin sehingga keyakinan diturunkan ke "rendah". Jarak dari RSSI hanya kisaran kasar.
- **Sumber sinyal.** AP yang sedang tersambung dibaca tiap 0,4 detik. AP lain hanya dari hasil pemindaian, yang dibatasi Android (sekitar 4 kali per 2 menit di Android 9+), jadi lebih lambat. Tombol **Target ⟳** berganti AP.
- **Titik posisi.** **📍 Tandai** menambahkan simpul `access-point` ber-id `est-site-wifi-<bssid>` ke peta (tanpa menghapus data lain; tombol 🗑 ikut menghapusnya), diberi catatan PERKIRAAN KASAR dan keyakinannya. Di mode Putar titik = posisi HP digeser sejauh jarak kasar dari RSSI ke arah sapuan (keyakinan selalu rendah).
- **Kode.** `EmeDirection.kt` (hitungan murni, diuji lewat JVM di `EmeDirectionTest.kt`), `WifiDirectionFinder.kt` (sensor, WiFi, GPS), `EmeCompassView.kt` (gambar kompas), `EmeFinderPanel.kt` (panel dan tombol), tersambung di `NetMapPane.kt`. Manifest: izin `CHANGE_WIFI_STATE` (untuk `startScan`).
- **Belum dicoba di HP dan belum dikompilasi**: sandbox pembuatan kode ini tidak punya Android SDK maupun kompiler Kotlin. Rumus sapuan dan pencarian posisi sudah dicek lewat simulasi terpisah (galat arah sekitar 2 sampai 4 derajat pada model ideal, galat posisi 0,2 m tanpa derau pada jalur berbentuk L), tetapi sensor kompas dan RSSI nyata jauh lebih berisik. Jalankan `./gradlew testDebugUnitTest` lalu uji di HP sebelum diandalkan.

## Baru: EME punya letak menara, pemilih berkas asli, dan pengukuran di latar (belum dikompilasi)
- **1. Letak menara, tanpa koneksi keluar.** Modem hanya memberi ID sel, jadi ada dua sumber posisi, keduanya di HP:
  - **Perkiraan dari survei** (`overlay/SiteEstimator.kt`): titik ukur satu sel (teknologi + ID sel + operator) diolah menjadi satu site dengan rata-rata berbobot dari **8 titik terkuat** (3 dB = bobot dua kali). Syarat: minimal 3 titik dan sebaran titik minimal 60 m; bila semua titik berdekatan, letak menara tak bisa dibedakan dari letak HP, jadi tidak ada perkiraan. Hasilnya node `cell-site` ber-id `est-site-<teknologi>-<operator>-<sel>`, bernama "Perkiraan site · …", `dataSource: survey`, dan `cellId` sama dengan `servingCellId` titik ukur (peta menghubungkannya). Catatan node menyebut jumlah titik, sebaran, simpangan titik terkuat, dan keyakinan **rendah** (kurang dari 6 titik atau sebaran < 150 m) atau **sedang**; tidak pernah "tinggi", dan tertulis bahwa ini perkiraan kasar, bias bila pengukuran hanya di satu sisi menara. Maksimal 40 site. Dihitung ulang tiap pengiriman dari riwayat titik yang tersimpan di peta (maks 300), jadi pengukuran lintas hari ikut.
  - **Database sel milik pengguna** (`overlay/CellDbImport.kt`): **Impor data** menerima berkas format OpenCelliD (header `radio,mcc,net,area,cell,unit,lon,lat,range,...`; kolom dicari menurut nama, urutan bebas). UMTS/LTE/NR menjadi site 3G/4G/5G (`db-…`, `dataSource: imported`); GSM dan CDMA dilewati. Hanya sel dalam **25 km dari titik ukur terakhir** (terdekat lebih dulu; tanpa titik ukur, dari awal berkas), maksimal **3000** site, karena tiap impor menulis ulang dataset peta. Site dari database **ditambahkan** tanpa menghapus data lain (`__wrtAddNodes`), dan sel yang sudah punya site dari database tidak diperkirakan lagi. Berkas RF Atlas biasa (JSON/CSV) diimpor seperti dulu dan tetap MENGGANTI seluruh dataset.
  - Nomor sel: Android memberi ECI 28-bit untuk LTE dan CID 28-bit untuk UMTS, sama dengan kolom `cell` OpenCelliD; NR memakai NCI. WRT tidak mengunduh apa pun: unduh database sel sendiri lalu impor.
- **2. Pemilih berkas asli.** **Impor data** kini membuka pemilih berkas Android lewat `ImportPickerActivity` (tembus pandang, tanpa izin penyimpanan, hanya berkas yang dipilih). Batas baca 16 MB, penanda BOM dibuang, berkas biner ditolak dengan pesan jelas (`ImportText`). Data RF Atlas biasa dibatasi 3 juta karakter. Bila HP tidak punya aplikasi pemilih berkas, otomatis jatuh ke papan klip seperti dulu. Hasil diserahkan lewat `ImportInbox` (satu proses); dibuang bila peta sudah ditutup.
- **3. Pengukuran saat WRT di belakang aplikasi lain.** Selama **Mulai ukur** berjalan, `OverlayService` dinaikkan ke tipe foreground service **lokasi** (`FgsMode`): Android 14+ memakai `specialUse|location`, Android 10-13 `location`, sebelumnya tanpa tipe. Tipe lokasi **tidak dipasang terus-menerus**: di Android 14+ memasangnya tanpa izin lokasi melempar SecurityException, jadi hanya naik saat mengukur dan turun saat berhenti atau peta ditutup. Notifikasi berubah menjadi "Mengukur sinyal EME (lokasi aktif)". Semua `startForeground` kini lewat `startFg()` supaya tipe tidak jatuh ke tipe manifest. Berubah di manifest: izin `FOREGROUND_SERVICE_LOCATION`, `OverlayService` bertipe `specialUse|location`, `ImportPickerActivity`. Bila sistem menolak menaikkan tipe, muncul toast dan pengukuran tetap jalan selama peta terlihat.
- Uji baru: `FgsModeTest`, `ImportTextTest`, `CellDbImportTest`, `SiteEstimatorTest`; `NetMapAssetsTest` bertambah. Skrip jembatan (`__wrtLivePush` dengan site, `__wrtLiveRows`, `__wrtAddNodes`, `__wrtLiveClear`) diuji di Node dengan stub: 19 skenario lolos. **Kotlin belum dikompilasi dan belum dicoba di HP**; hanya keseimbangan kurung diperiksa. Jalankan `./gradlew testDebugUnitTest`.
- Risiko yang belum terbukti di HP: (a) Android bisa menolak menaikkan tipe lokasi dari overlay saat WRT di belakang; bila titik berhenti masuk di luar WRT, penyebabnya mungkin ini atau perlu izin `ACCESS_BACKGROUND_LOCATION` (sengaja belum diminta: sensitif dan diawasi Play). (b) Perkiraan site bisa meleset ratusan meter; jangan dipakai sebagai lokasi menara pasti. (c) Pemilih berkas di sebagian HP menutup overlay sebentar; peta tetap ada saat kembali.
- Cek di HP: Mulai ukur, buka aplikasi lain, lihat notifikasi berubah dan titik tetap masuk; berjalan mengelilingi satu sel 5+ menit lalu cari "Perkiraan site"; impor berkas OpenCelliD dan lihat toast jumlah menara serta site "Menara DB"; impor JSON RF Atlas biasa (dataset diganti); batalkan pemilih (toast "Impor dibatalkan"); 🗑 menghapus titik nyata dan perkiraan site tetapi tidak site dari database.
- Masih belum ada: `READ_PHONE_STATE` (bila `getAllCellInfo()` kosong di HP tertentu), sel tetangga (hanya sel melayani yang dicatat), dan arah sektor (azimut) site.

## Baru: EME lebih tangguh dan lengkap: saringan posisi, alasan jelas bila titik tak muncul, ringkasan sesi, hapus titik nyata (belum dikompilasi)
- **Saringan posisi lebih ketat** (`LiveRfRows.rejectReason`): selain lokasi tiruan, koordinat tidak valid, dan akurasi buruk (> 30 m), kini posisi **basi** (umur > 10 detik, cache GPS) dan posisi saat HP **melaju > 20 m/s** (sekitar 72 km/jam) dibuang. Alasannya: posisi diambil sekali di awal pengumpulan, jadi pada kecepatan tinggi titik bergeser puluhan meter dari tempat sinyal terbaca. Ini menutup celah "belum ada saringan kecepatan" di catatan sebelumnya.
- **Hitungan sesi** (`LiveRfRows.Stats`): titik yang masuk, posisi yang ditolak per alasan (tiruan, akurasi, basi, cepat, tidak valid), dan titik terakhir (teknologi, dBm, ID sel).
- **Baris ringkasan** di bawah tombol Mulai ukur, hanya tampak saat mengukur, mis. `12 titik · 4G -95 dBm · sel 12345678 · 3 ditolak`; sebelum ada titik: `Menunggu GPS dan sinyal sel…`.
- **Penjelasan bila macet**: bila 45 detik berlalu tanpa satu titik pun, muncul satu toast berisi sebabnya: belum ada posisi GPS (keluar ke tempat terbuka, nyalakan Lokasi), akurasi kurang, HP terlalu cepat, posisi basi, lokasi tiruan, atau posisi ada tetapi modem tidak memberi sel melayani. Dicek tiap 15 detik, disebut sekali per sesi.
- **Tombol 🗑 Hapus titik nyata** di baris kontrol: perlu dua ketukan dalam 4 detik. Hanya menghapus titik berawalan `live-` (`__wrtLiveClear` di `NetMapAssets.SHIM_JS`); data lain tidak disentuh. Bila tidak ada data lain tersisa, penyimpanan peta dikosongkan dan peta dimuat ulang. Toast menyebut jumlah yang dihapus.
- Berubah: `LiveRfRows.kt` (Fix punya `speedMps` dan `ageMs`, bernilai awal null jadi pemanggil lama tidak rusak), `LiveRfSampler.kt` (hitungan, cek macet, `onStats`), `NetMapPane.kt` (baris ringkasan dan tombol hapus), `NetMapAssets.kt` (`__wrtLiveClear`).
- Uji: `LiveRfRowsTest` bertambah 7 kasus (posisi basi, kecepatan, urutan alasan, hitungan, baris ringkasan, petunjuk macet), `NetMapAssetsTest` bertambah 1. Skrip `__wrtLiveClear` diuji di Node dengan stub (7 skenario: sebagian dihapus, semua dihapus lalu muat ulang, tanpa titik nyata, storage kosong, JSON rusak, bukan array). **Belum dikompilasi dan belum dicoba di HP**, karena sandbox tidak punya Android SDK atau kompilator Kotlin; sintaks hanya diperiksa keseimbangan kurung.
- Cek di HP: Mulai ukur lalu lihat baris ringkasan berubah; matikan GPS atau masuk ruangan 1 menit lalu tunggu toast penjelasan; naik kendaraan > 72 km/jam (hitungan ditolak naik, titik berhenti); ketuk 🗑 sekali (hanya toast), dua kali (titik nyata hilang, data lain tetap).
- Masih belum ada: koordinat menara operator, pemilih berkas asli untuk impor, `READ_PHONE_STATE`, dan foreground service lokasi untuk pengukuran saat WRT di belakang aplikasi lain.

## Baru: EME memakai lokasi dan sinyal nyata, bukan data demo (belum dikompilasi)
- Penyebab "lokasi simulator": peta RF Atlas hanya membawa data demo sintetis (operator DemoNet, koordinat tetap di sekitar Jakarta) dan tidak pernah menerima posisi atau sinyal dari HP.
- Alur: di Engine Mapping Edge, ketuk **● Mulai ukur** (baris di bawah header peta). Bila izin lokasi presisi belum ada, WRT terbuka sebentar untuk memintanya lalu kembali ke belakang; ketuk Mulai ukur sekali lagi. Titik muncul setelah GPS mengunci, bertanda **DATA SURVEI**. **■ Henti ukur** menghentikannya; titik yang sudah masuk tetap ada. Menutup peta juga menghentikan pengukuran.
- Isi titik: posisi GPS HP + kekuatan sel yang sedang melayani (4G: RSRP/RSRQ/SINR, 3G: RSCP/EcNo, 5G: SS-RSRP/RSRQ/SINR), cell ID, dan MCC-MNC. Sel 2G tidak dikenal RF Atlas dan dilewati. Nilai "tidak tersedia" dari modem dibuang, tidak ditebak.
- Titik dari **lokasi tiruan tidak dicatat** (`Location.isMock`), termasuk dari MockLocationService milik WRT sendiri. Pengguna diberi tahu sekali. Titik dengan akurasi GPS lebih buruk dari 30 m juga dibuang.
- Akurasi sinyal: tiap titik adalah **median dari 4 pembacaan modem** (selang 0,3 detik), bukan satu pembacaan. Di Android 10+ pembacaan diminta baru lewat `requestCellInfoUpdate` (batas tunggu 1,5 detik, lalu cadangan `getAllCellInfo`); pembacaan yang cap waktunya lebih tua dari 5 detik dibuang. Sel yang muncul di kurang dari separuh pembacaan dibuang. `notes` tiap titik mencatat akurasi GPS, jumlah pembacaan, dan sebaran (selisih terbesar-terkecil, dB) sebagai petunjuk kestabilan. Di Android 9 ke bawah tidak ada permintaan baru, jadi median hanya menyaring cap waktu dan tidak menambah kesegaran.
- Posisi diambil sekali di awal pengumpulan (sekitar 1 detik); HP yang bergerak cepat bisa bergeser beberapa meter dari titiknya. Belum ada saringan kecepatan.
- Laju kirim: paling cepat tiap 8 detik; dikirim bila HP pindah 20 m atau lebih, sel berganti, atau sudah 30 detik. Maksimal 300 titik nyata disimpan; yang lama dibuang.
- **Hapus demo: Ya/Tidak** (tombol di sebelah Mulai ukur): bila Ya, data demo bawaan dibuang saat titik nyata pertama masuk. Tombol "Dataset contoh dipulihkan" di peta mengembalikan data demo, tetapi sekaligus mengganti seluruh isi peta.
- Penting: impor RF Atlas **mengganti seluruh dataset**, jadi `__wrtLivePush` (di `NetMapAssets.SHIM_JS`) membaca data yang ada dari localStorage lebih dulu dan menggabungkannya (titik nyata baru di depan, lalu titik nyata lama, lalu data pengguna lain). Akibatnya peta menampilkan toast "N node berhasil diimpor" dan memilih titik terbaru tiap pengiriman.
- Izin: `MainActivity` punya metode channel `locationPermissionStatus` dan `requestLocationPermission` (pembungkusnya `NativeBridge.locationPermissionStatus/requestLocationPermission`), plus extra Intent `wrt_request_location` yang dipakai overlay. Bila pengguna menolak dan sistem memblokir, WRT membuka pengaturan aplikasi. `READ_PHONE_STATE` sengaja belum ditambahkan; tambahkan hanya bila `getAllCellInfo()` kosong di HP.
- Kode baru: `location/LiveLocationPermission.kt`, `overlay/LiveRfRows.kt` (logika murni), `overlay/LiveRfSampler.kt` (GPS + modem, tanpa Google Play Services). Berubah: `MainActivity.kt`, `NetMapPane.kt`, `NetMapAssets.kt`, `native_bridge.dart`.
- Uji: `LiveRfRowsTest` dan `LiveLocationPermissionTest` (JVM). Skrip `__wrtLivePush` diuji terpisah di Node dengan stub DOM (5 skenario: hapus demo, pertahankan data pengguna, batas 300, storage kosong, masukan tidak valid). Belum dikompilasi dan belum dicoba di HP, karena sandbox tidak punya Android SDK atau kompilator Kotlin/Dart.
- Risiko yang belum terbukti di HP: (0) Android bisa membatasi laju `requestCellInfoUpdate`; bila pembacaan segar sering kosong, titik berkurang atau berhenti masuk, dan ambang umur 5 detik atau jumlah pembacaan perlu disesuaikan. (1) membaca lokasi saat WRT tidak di depan (overlay di atas aplikasi lain) bisa dibatasi Android sebagai "hanya saat dipakai"; bila titik berhenti masuk di luar WRT, itu penyebabnya dan perlu foreground service bertipe location. (2) Beberapa HP mengosongkan `getAllCellInfo()` tanpa `READ_PHONE_STATE`.
- Belum ada: koordinat menara/site operator. Modem hanya memberi ID sel, bukan letak menara; peta menampilkan posisi HP dan kuat sinyalnya, bukan lokasi menaranya. Butuh sumber data (database sel atau input survei) dan keputusan soal aturan "tanpa koneksi keluar".

## Baru: pemetaan jaringan RF Atlas di W-Enggine (belum dikompilasi)
- Alur: ketuk W Engine, kolom terbuka, lalu ketuk kartu **Engine Mapping Edge** (lencana EME) di baris paling atas kolom. Kartu itu membuka peta 3D RF Atlas di dalam kolom, dengan header Kembali / Muat ulang / Tutup seperti halaman router.
- Isi peta: build `dist/` dari `RF-Atlas-3D-Source.zip`, disalin ke `android/app/src/main/assets/rf_atlas/`. Dilayani dari domain semu `appassets.androidplatform.net`, jadi tidak pernah keluar ke internet.
- Privasi: tautan font Google dibuang dari `index.html` dan CSS bundel (prakoneksi dan `@import`). Semua permintaan ke luar domain semu diblokir di `NetMapPane.shouldInterceptRequest`, dan navigasi keluar dibatalkan.
- Ekspor JSON/CSV: unduhan blob RF Atlas dicegat (`NetMapAssets.SHIM_JS`) lalu dibagikan lewat lembar Simpan/Bagikan Android. Berkas sementara ada di cache aplikasi dan dibagikan lewat FileProvider, tanpa izin penyimpanan.
- Impor: `<input type=file>` tidak bisa memanggil pemilih berkas dari jendela overlay, jadi **Impor data** membaca papan klip. Salin isi berkas CSV/JSON dulu, lalu ketuk Impor data di peta.
- Data bawaan RF Atlas (site, sektor, titik ukur) tetap sintetis dan tersimpan di penyimpanan WebView W-Enggine. Bukan data operator.
- Perubahan kode: `NetMapPane.kt`, `NetMapAssets.kt`, dan `NetMapAssetsTest.kt` (baru); `OverlayService.kt` (tombol, holder, buka/tutup).
- Uji: `NetMapAssetsTest` (JVM). Skrip jembatan JS diuji terpisah dengan stub DOM di Node (ekspor blob, ekspor fetch, klik tautan biasa, klik input file, dan pengiriman impor). Belum dikompilasi dan belum dicoba di HP, karena sandbox tidak punya Android SDK. Peta 3D butuh WebGL di WebView; kolom bisa dibesarkan lewat Atur ukuran.
- Belum ada: pemilih berkas asli untuk impor. Pengisian peta dengan sinyal yang diukur sekarang ada (lihat bagian paling atas).

## Baru: kotak kecil W Engine di tepi kanan layar, posisi tetap (belum dikompilasi)

- Tertutup: **kotak kecil bersudut membulat** (40 dp) di **tepi kanan layar, tepat di tengah tinggi layar, posisi tetap**. Tidak bisa diseret dan tidak pindah sisi; posisi lama yang pernah tersimpan (`wrt_edge`) tidak dipakai lagi. Isinya lambang "W" saja (tulisan "Enggine" tidak terbaca sekecil itu), diwarnai menurut tema (`WEngineView.markFor`, memakai `LogoTint`); bingkainya oranye tema. Ketuk kotak = kapsul W Engine; ketuk kapsul = semua fitur; ketuk di luar = kembali jadi kotak.
- Aset baru: `res/drawable-nodpi/w_engine_mark.webp` (lambang W dipotong dari `w_engine_logo.webp`).
- Mengubah letak: `EdgeDock.FIXED_Y_FRACTION` (0 = atas, 1 = bawah, 0,5 = tengah). Ukuran: `EdgeDock.SIZE_DP`.
- Tes: `EdgeDockTest` diperbarui. **Belum dikompilasi/dijalankan.** Di HP: kotak tampil di kanan tengah dan tidak bergeser saat digeser; putar layar (tetap di kanan tengah); ganti tema Terang dan Gelap (lambang terbaca di keduanya); ketuk kotak, kapsul, lalu kolom; tutup kolom (kotak kembali ke tempat yang sama).

## Baru: WiFi Lapis 3 di Pengaturan WiFi (belum dikompilasi)

- **Atur kanal & daya**: kanal, lebar kanal, daya, mode; pilih lalu **Terapkan**. Nilai asli dicadangkan, **Kembalikan** memulihkannya. Kolom yang formatnya tak dikenal atau muncul ganda (dua pita) hanya ditampilkan.
- **Daftar perangkat**: nama, IP, MAC (`/api/wlan/host-list`, cadangan `/api/lan/HostInfo`).
- **Sandi**: ditanya sekali saat diperlukan, diuji ke router, baru disimpan terenkripsi.
- Tes baru: `RouterTuneTest`. Belum dites di router sungguhan.

## Baru: bagian WiFi baca-saja di W-Enggine (Lapis 1 dan 2) dan halaman Pengaturan WiFi terpisah (belum dikompilasi)

- **Bagian baru "WiFi"** di daftar kolom W-Enggine (setelah Jaringan; bisa dilipat seperti bagian lain). Hanya baca, **tidak pernah meminta sandi**. Baris: *Nama*, *Pita* (GHz · standar), *Kanal* (nomor · lebar), *Kecepatan tautan* (Mbps, plus ↓/↑ bila Android memberi), *Sinyal* (kata · dBm, berwarna), *Perangkat*, *4G router*, *Data router*. Bila ada saran, muncul **satu baris** kuning di bawahnya (mis. "Kanal 6 ramai (5 WiFi lain), pindah ke 11").
- **Lapis 1, dari HP sendiri** (`overlay/WifiStatus.kt`, `WifiStatusReader`): dibaca tiap detik, hanya saat barisnya tampak (bagian tidak dilipat dan tidak ada halaman lain yang menutup daftar). Nama, pita, kanal, kecepatan tautan, dBm, IP (dengan panjang awalan, mis. `/24`), gateway, dan DNS dari `WifiInfo`/`LinkProperties` (DNS jaringan WiFi itu sendiri, bukan DNS pilihan VPN WRT; tampil di baris Alamat IP, Gateway, DNS); lebar kanal dan keamanan dicocokkan dari hasil pindai terakhir Android (berdasarkan BSSID); standar (n/ac/ax) dari Android 11+. Tidak memicu pindai baru (dibatasi sistem dan boros baterai); hasil pindai disimpan 5 detik dan yang lebih tua dari 10 menit diabaikan. Nama WiFi butuh izin Lokasi **dan** Lokasi HP menyala; bila tidak, barisnya kuning dan menyebut yang kurang, dan muncul tombol **Izinkan Lokasi** (membuka pengaturan izin WRT) atau **Nyalakan Lokasi** (membuka pengaturan Lokasi HP) sesuai yang kurang. Bila hasil pindai Android belum memuat WiFi ini, keamanan diambil dari `WifiInfo.currentSecurityType` (Android 12+; kode PSK ditulis "WPA/WPA2" karena tidak membedakan keduanya). Bagian lama "Wi‑Fi" di Jaringan tidak diubah.
- **Lapis 2, dari router tanpa sandi** (`overlay/RouterLive.kt`, `RouterOpen`): tiap ~5 detik di thread latar, satu permintaan sekaligus, hanya saat layar menyala dan barisnya tampak. Membaca `/api/monitoring/status`, `traffic-statistics`, `month-statistics`, `/api/net/current-plmn`, `/api/device/signal` pada alamat router **hanya bila gateway WiFi termasuk lima alamat yang diizinkan** (`RouterHost.ALLOWED`). Klien dipakai dengan sandi kosong, jadi tidak pernah login. Tiap alamat dicoba sendiri: dijawab → dipakai; minta login → dilewati diam-diam (dicoba lagi tiap 60 detik) dan barisnya menulis "Router minta login"; firmware tak dikenal → baris 4G router menulis sebabnya ("Router ini tidak membuka data tanpa sandi", "Router tidak menjawab", atau "Alamat router tidak didukung") dan router seperti itu **tidak ditanya lagi tiap 5 detik**, hanya tiap 60 detik (percobaan ulang berkala). Baris 4G router berwarna menurut RSRP (hijau/kuning/merah, ambang sama dengan batang sinyal seluler); bila RSRP ≤ -105 dBm, baris saran menulis "Sinyal 4G router lemah" (urutan saran: keamanan, sinyal WiFi lemah, sinyal 4G lemah, kanal ramai). Jenis jaringan kini juga mengenali kode 3G HSPA+ 64QAM/MIMO dan EVDO (10, 11, 12, 17, 18) dan operator AXIS (51008) tampil sebagai XL. **Belum dites di router sungguhan**: alamat mana yang terbuka bergantung firmware.
- **Jumlah perangkat**: dari router (`CurrentWifiUser`, "N terhubung"). Bila router tidak memberinya, diperkirakan dengan memeriksa tiap alamat di subnet (`LanScan`): sambungan TCP ke port 80/443, "ditolak" dihitung hidup. Hasil "±N perangkat aktif" (perangkat yang tidur tidak terhitung); sekali per 60 detik, hanya ke alamat pribadi, paling banyak satu /24, lewat jaringan WiFi (bukan VPN WRT).
- **Saran satu baris** (`WifiAdvice`, murni): urutan keamanan (WiFi tanpa sandi atau WEP) → sinyal ≤ −80 dBm → kanal ramai (≥ 3 WiFi lain menimpa kanal kita dan ada kanal yang jelas lebih lega: 1/6/11 di 2,4 GHz; 36–48 dan 149–161 di 5 GHz). Saran kanal hanyalah perkiraan dari daftar WiFi sekitar.
- **Pengaturan WiFi dipisah** dari Pengaturan umum, tetap di dalam kolom: halaman sendiri berisi Periksa, Percepat WiFi, 4G saja, Otomatis, Kembalikan, dan Buka halaman router (tombol-tombol lama, tidak diubah). Dibuka dari tombol **Pengaturan WiFi** di bagian WiFi atau dari halaman Pengaturan umum; tombol dasar berubah jadi "Kembali". Halaman router yang dibuka dari sini kembali ke halaman ini. Pengaturan umum kini hanya Tampilan dan Ukuran kolom, plus satu tombol penunjuk ke Pengaturan WiFi.
- **Belum ada**: Lapis 3 (ubah kanal/lebar kanal/daya/mode dan daftar perangkat lengkap dengan nama dan IP, dengan sandi ditanya sekali saat tombolnya ditekan). Tombol Percepat WiFi yang lama memakai sandi dari Pengaturan WRT › Router.
- Tes baru: `WifiLiveTest` (format, keamanan, saran kanal, pengurai HiLink, hitungan subnet/penyapuan). Jalankan `./gradlew testDebugUnitTest`. **Belum dikompilasi/dijalankan.** Di HP: buka kolom, bagian WiFi harus berisi nama dan angka; matikan Lokasi (nama jadi kuning dengan alasan, tombol Nyalakan Lokasi membuka pengaturan Lokasi; cabut izin Lokasi WRT lalu tombol Izinkan Lokasi membuka pengaturan izin WRT); baris Alamat IP, Gateway, dan DNS terisi dan jadi "—" saat HP tidak di WiFi; lipat bagian WiFi (tidak ada permintaan ke router lagi); di WiFi router HiLink lihat Perangkat dan 4G router terisi; di WiFi lain (bukan HiLink) Perangkat menjadi "±N" setelah beberapa detik; tombol Pengaturan WiFi membuka halaman terpisah dan "Kembali" kembali ke daftar; ganti tema dari Pengaturan lalu buka Pengaturan WiFi (tetap terbaca).

## Baru: satu tombol Pengaturan W-Enggine dan logo W-Enggine di semua tema (belum dikompilasi)

- **Satu tombol "Pengaturan"** di dasar kolom W-Enggine (menggantikan "Atur ukuran") membuka satu halaman di dalam kolom yang memuat SEMUA pengaturan: *Tampilan* (Tema, Efek partikel), *Ukuran kolom* (Atur ukuran), dan *Router dan WiFi* (Periksa, Percepat WiFi, 4G saja, Otomatis, Kembalikan, Buka halaman router, beserta keterangan hasilnya). Tombolnya berubah jadi "Kembali" saat halaman terbuka. Bagian "Tampilan" dan tombol router dihapus dari daftar status supaya tidak ada pengaturan yang tersebar; daftar tetap menampilkan status (Jaringan, Server, Kecepatan WiFi sebagai baca-saja, Sistem).
- Ganti tema atau partikel dari halaman ini: kolom dibangun ulang lalu halaman pengaturan dibuka lagi di posisi gulir yang sama. Halaman router yang dibuka dari sini kembali ke halaman pengaturan saat ditutup. "Atur ukuran" menutup halaman lalu menyalakan lapisan crop. Tombol AICC tetap tersembunyi selama halaman pengaturan atau router terbuka (sebelumnya `refreshDock` memunculkannya lagi tiap detik saat halaman router terbuka).
- **Logo W-Enggine tampil di semua tema**, warnanya menyesuaikan: gambar logo yang sama diwarnai ulang saat tema berganti (`LogoTint`: keluarga putih → warna teks utama tema, keluarga oranye → oranye tema, alfa tepi dipertahankan; dibuat sekali per palet lalu disimpan). Tema terang tidak lagi jatuh ke teks "W ENGINE"; teks hanya cadangan bila gambar gagal dimuat. `EnginePalette.useLogo` dihapus.
- Tidak berubah: menu pengaturan AICC (`AiDrawer`, di balik PIN) dan tile Tema/Efek partikel di Pengaturan WRT tetap ada karena itu pengaturan AICC dan aplikasi WRT, bukan kolom W-Enggine; semuanya menulis ke pilihan yang sama (`AiPrefs`).
- **Belum dikompilasi/dijalankan.** Jalankan `./gradlew testDebugUnitTest` (tes baru: `LogoTintTest`; `OverlayThemeTest` diperbarui). Di HP: buka kolom › Pengaturan, ganti Tema ke Terang dan Gelap (logo di kapsul dan kepala kolom harus terbaca di keduanya), ganti Efek partikel, ketuk Periksa lalu Buka halaman router lalu tutup (kembali ke Pengaturan), Atur ukuran, lalu Tutup dan buka lagi kolom.

## Baru: halaman router dibuka di dalam W-Enggine dengan tampilan sendiri (belum dikompilasi di HP)
- Tombol **Buka halaman router** (bagian Kecepatan WiFi) memuat `http://<alamat router>/html/content.html` di dalam kolom, menggantikan daftar status. Baris atas: ‹ Kembali, ⟳ Muat ulang, ✕ Tutup; bar kemajuan tipis; pesan galat bila router tak terjangkau.
- **Tampilan sendiri**: WebView biasa, lalu CSS tema W-Enggine (latar, teks, tautan, kolom isian, tombol oranye) disuntikkan tiap halaman/menu router berganti (`RouterSkin`, `overlay/RouterWebPane.kt`). Isi dan fungsi halaman tetap milik router. Ikut tema gelap/terang W-Enggine; ganti tema menutup halaman (isi kolom dibangun ulang).
- Keamanan: hanya host router yang dimuat (tautan keluar diblokir), tanpa akses berkas, tanpa simpan isian formulir; WebView dihancurkan saat halaman/kolom ditutup. Cookie tidak dihapus karena dipakai bersama WRT Web.
- Papan ketik: jendela kolom biasanya tidak fokus; selama halaman router terbuka, jendela dibuat fokus (`setWindowFocusable`) lalu dikembalikan saat ditutup. Bila WiFi router tak punya internet, proses diikat ke jaringan Wi-Fi selama halaman terbuka (`RouterNet`), dilepas saat ditutup.
- **Belum diuji di perangkat.** Cek: login router bisa diketik dan papan ketik muncul; menu router berpindah dan tetap berwarna tema; tema terang tetap terbaca; ‹ dan ✕; tutup kolom saat halaman terbuka; ikon/gambar bawaan router tidak hilang (CSS sengaja tidak menghapus gambar latar umum, hanya pada tombol).

## Baru: Kecepatan WiFi di kolom W-Enggine (router Huawei HiLink) (belum dikompilasi di HP)
- Bagian baru **Kecepatan WiFi** di kolom W-Enggine (lipat/buka seperti bagian lain): baris *Router*, *WiFi router* (mode · kanal · daya), *Mode jaringan*, dan tombol **Periksa**, **Percepat WiFi**, **4G saja**, **Otomatis**, **Kembalikan**.
- **Percepat WiFi** hanya menaikkan, tidak pernah menurunkan, dan hanya menyentuh kolom yang ada di jawaban router: daya pancar < 100% menjadi 100%, mode `b` atau `b/g` menjadi `b/g/n`, kanal tetap menjadi otomatis. Nilai asli dicadangkan lebih dulu; **Kembalikan** memulihkannya. WiFi router restart sekitar 15 detik setelah perubahan, lalu panel membaca ulang sendiri.
- **4G saja / Otomatis** mengubah mode jaringan seluler router (`/api/net/net-mode`). 4G saja membantu bila router sering lompat ke 3G; di tempat sinyal 4G lemah, pilih Otomatis.
- Alamat dan login router diisi di **Pengaturan WRT > Lokasi & overlay > Router (Kecepatan WiFi)** (`router_settings_screen.dart`). Kata sandi disimpan terenkripsi (Keystore, seperti kunci API) dan hanya dikirim ke satu dari lima alamat router yang diizinkan.
- Kode: `overlay/RouterWifi.kt` (XML, sandi login HiLink tipe 4, rencana perubahan, cadangan, klien HTTP lewat jaringan Wi-Fi tanpa proxy/VPN), bagian di `OverlayService.buildBody`, `AiPrefs` (router_*), channel `setRouterConfig`/`routerConfig`.
- `AndroidManifest` kini memakai `res/xml/network_security_config.xml`: teks biasa (http) tetap dilarang kecuali ke 192.168.8.1, 192.168.3.1, 192.168.1.1, 192.168.0.1, 192.168.100.1.
- Tes: `RouterWifiTest` (18 kasus; bagian murni sudah dikompilasi dan lolos di JVM), `StatusLayoutTest.speedSectionIsPersistedInFixedOrder`.
- **Belum diuji pada router sungguhan.** Yang perlu dicek di HP: (1) Periksa menampilkan mode/kanal/daya; (2) login dengan kata sandi benar dan salah (pesan jelas, tidak mengulang otomatis); (3) Percepat WiFi lalu Kembalikan; (4) 4G saja lalu Otomatis; (5) firmware dua pita (B525 dst.) memakai `multi-basic-settings` dan belum didukung; (6) lebar pita (20/40 MHz) hanya ditampilkan bila ada, tidak diubah karena nilainya beda antar firmware.

## Baru: kolom W-Enggine lebih rapi: bagian lipat, warna kondisi, grafik mini, kontrol partikel (belum dikompilasi)
- **Bagian lipat**: baris dikelompokkan jadi *Jaringan* (Jaringan, Wi‑Fi, Sinyal, Unduh, Unggah), *Server* (Gateway, DNS, proxy), *Sistem* (Perangkat, CPU, Linux, Android, Lokasi tiruan), lalu *Tampilan* (Tema, Efek partikel). Ketuk judul untuk melipat; status disimpan (`AiPrefs.collapsedSections`) dan terbaca pembaca layar ("dilipat/terbuka").
- **Warna kondisi** (`StatusTone`): CPU ≥60% kuning, ≥85% merah; Wi‑Fi 1 batang merah, 2 kuning, 3–4 hijau; proxy WRT aktif dan DNS dari WRT hijau. Warna memakai palet tema yang sudah lolos uji kontras.
- **Grafik mini** 30 detik untuk Unduh (hijau) dan Unggah (oranye), `RateHistory` + `SparkView`; skala punya batas bawah 8 KB/s agar derau tidak tampak seperti lonjakan. Riwayat terus terisi walau kolom tertutup.
- **Ketuk lama pada baris = salin nilainya** (dengan getar singkat dan toast).
- **Efek partikel: Mati / Hemat / Penuh** (`ParticleMode`), di kolom (bagian Tampilan) dan Pengaturan WRT > Lokasi & overlay. Hemat: 6 partikel, 2 orbit, ±15 fps. Mati otomatis saat penghemat baterai Android menyala (dicek tiap detik, tanpa membangun ulang); "Hapus animasi" Android = gambar diam. Bawaan tetap Penuh.
- Tes: `StatusLayoutTest` (ambang warna, riwayat, bagian lipat, profil partikel), `test/overlay_theme_bridge_test.dart`.
- **Belum dikompilasi/dijalankan.** Jalankan `./gradlew testDebugUnitTest` dan `flutter test`. Di HP: lipat/buka tiap bagian lalu tutup-buka kolom (status tetap), ketuk lama baris Wi‑Fi/CPU/DNS, ganti Efek partikel lalu nyalakan penghemat baterai, dan ganti tema saat bagian ada yang terlipat.

## Baru: animasi atom/neutron di kolom W-Enggine (belum dikompilasi)
- Latar daftar status kolom W-Enggine kini berisi animasi atom: inti (proton oranye + neutron abu-biru yang bergetar halus), tiga orbit miring dengan elektron berekor yang berputar berlawanan arah dan beda kecepatan, serta 16 partikel kecil yang melayang dan berkelip pelan. Sengaja redup (alfa rendah) supaya teks tetap terbaca; warna mengikuti tema (`OverlayTheme.EnginePalette`).
- Hemat baterai: berjalan hanya saat daftar tampak (`Drawable.setVisible` + listener attach/detach), dibatasi sekitar 30 fps, dan diam total bila "Hapus animasi" Android aktif (`MotionPref.reduced`).
- Kode: `overlay/NeutronDrawable.kt` (`NeutronMath` murni + `NeutronDrawable`), dipasang sebagai `background` ScrollView di `OverlayService.buildBody`. Tes: `NeutronMathTest` (elektron tetap di elipsnya, partikel tetap di bingkai, gerak pelan, arah orbit).
- **Uji di HP**: buka kolom di tema gelap dan terang (teks harus tetap jelas), ganti tema (animasi ikut warna baru tanpa berhenti), tutup kolom (animasi berhenti), lalu nyalakan "Hapus animasi" (gambar diam). Bila terasa berat di HP lawas, turunkan `AMBIENT` atau frekuensi 33 ms.

## Baru: status lengkap di kolom W-Enggine: Wi-Fi, CPU, server, Linux (belum dikompilasi)
- Baris baru di kolom rinci (setelah "Lokasi tiruan"), diperbarui tiap detik di tempat: **Wi‑Fi** (nama, kecepatan tautan, pita 2,4/5/6 GHz), **CPU** (persen, jumlah inti, frekuensi, nama chip + arsitektur), **Gateway**, **Server DNS** (DNS pilihan WRT bila VPN WRT berjalan, selain itu DNS jaringan fisik), **Server proxy** (proxy WRT, tanda "terowongan" bila terowongan penuh), **Linux** (versi kernel + arsitektur), **Android** (rilis + API).
- Kode: `overlay/SystemStatus.kt` (`Fmt` murni + `SystemStatus` pembaca perangkat, tidak pernah melempar), tes `SystemStatusTest`.
- **Batas Android yang perlu diketahui**: (1) Nama Wi‑Fi butuh izin Lokasi WRT dan Lokasi menyala; bila tidak, baris menjelaskan sebabnya. (2) Android 8+ menutup `/proc/stat` untuk aplikasi biasa, jadi persen CPU bisa tidak muncul (inti dan chip tetap tampil); frekuensi juga hilang bila sysfs ditutup. Tidak memakai root agar tidak menambah beban tiap detik.
- "Server" saya artikan gateway, DNS, dan proxy WRT. Bila yang dimaksud server lain (mis. ping/latensi ke server tertentu), perlu ditambah terpisah.
- **Uji**: `./gradlew testDebugUnitTest`; di HP buka kolom, cek tiap baris di Wi‑Fi, data seluler, dan saat VPN WRT menyala.

## Baru: pengaturan Tema W-Enggine bisa dijangkau tanpa AICC/PIN (belum dikompilasi)
- Sebelumnya Tema hanya ada di menu pengaturan AICC (butuh AICC menyala, yang bawaannya mati, dan PIN). Kini juga ada di dua tempat lain: (1) kolom W-Enggine yang terbuka, baris **Tema** di dasar daftar rincian (Ikut WRT / Sistem / Gelap / Terang), langsung berlaku; (2) Pengaturan WRT > Lokasi & overlay > **Tema W Engine** (`_OverlayThemeTile`, lewat `NativeBridge.overlayTheme/setOverlayTheme`, dan `aiState` memuat `overlayTheme`). Ketiganya menyimpan ke `AiPrefs.overlayTheme`.
- `OverlayService.applyTheme(force)`: kolom dibangun ulang walau palet sama supaya tanda pilihan aktif pindah; posisi gulir dipertahankan.
- Tes: `OverlayThemeTest` (kontras tombol pilihan), `test/overlay_theme_bridge_test.dart`.
- **Catatan jujur**: belum dikompilasi/dijalankan (sandbox tanpa Kotlin/Flutter). Jalankan `./gradlew testDebugUnitTest` dan `flutter test`, lalu cek di HP: ganti tema dari kolom (kapsul langsung berubah, gulir tidak melompat), dari Pengaturan WRT (kapsul berubah dalam 1 detik), dan dari menu AICC.

## Baru: tema W-Enggine kini juga mengubah kapsul dan kolom rinci (belum dikompilasi)
- Pengaturan Tema (Ikut WRT / Sistem / Gelap / Terang) sudah ada di menu pengaturan AICC (bagian Tampilan), tetapi dulu hanya memengaruhi menu dan panel obrolan. Kapsul W-Enggine dan kolom rincinya selalu gelap.
- Sekarang keduanya ikut: palet gelap (warna lama persis) dan terang di `OverlayTheme.DARK_ENGINE` / `LIGHT_ENGINE`; `WEngineView.palette`; `OverlayService.applyTheme()` dicek tiap detik, saat layar/mode sistem berubah, dan langsung saat tema diganti (`AiDrawer.onThemeChanged`).
- Di tema terang merek digambar sebagai teks (logo gambar berhuruf putih tidak terbaca di latar terang); tema gelap tetap memakai logo.
- Tes baru di `OverlayThemeTest`: kontras teks dan warna status minimal 4,5:1 di atas wallpaper hitam dan putih, warna gelap lama tidak berubah.
- **Catatan jujur**: sandbox tidak punya kompiler Kotlin/Android SDK, jadi belum dikompilasi dan tes belum dijalankan (kurung sudah dicek seimbang). Jalankan `./gradlew testDebugUnitTest`, lalu cek di HP: ganti tema saat kolom terbuka (isi tidak berkedip/hilang), kapsul terang terbaca di atas wallpaper gelap, dan mode Sistem ikut saat mode gelap Android diganti.

## Baru: logo W-Enggine di kapsul (belum dikompilasi)
- Teks "W ENGINE" di kapsul diganti logo gambar `drawable-nodpi/w_engine_logo.webp` (19,6 KB; "W" oranye, "Enggine" putih). Berlaku di kapsul tertutup dan di kepala kolom terbuka (`WEngineView.embedded`), karena keduanya satu view.
- Bila gambar gagal dimuat, tampilan kembali ke teks lama. Lebar kolom perangkat mengikuti lebar logo (`brandW`).
- File: `WEngineView.kt`, `w_engine_logo.webp`, `design/original/w-enggine-logo.png`, `design/README.md`.
- **Uji dulu**: logo tajam dan tidak terpotong di kapsul tertutup dan terbuka; teks nama perangkat di bawahnya tidak bertabrakan; layar kecil dan font besar.

## Baru: W ENGINE hanya tampil di luar WRT (belum dikompilasi)
- Di dalam WRT kapsul dan kolom W ENGINE disembunyikan; keluar dari WRT, kapsul muncul lagi dalam keadaan tertutup (`DockRule.capsuleVisible`, `OverlayService.refreshCapsule`).
- Panel AICC yang dibuka dari dalam WRT (orb AI) tidak terpengaruh.
- Uji: buka WRT (kapsul hilang), tekan Home (muncul), buka kolom lalu kembali ke WRT (hilang), keluar lagi (kapsul tertutup).

## Baru: W Engine + AICC jadi satu kolom yang bisa dibuka-tutup, ukurannya bisa diatur ala crop (belum dikompilasi)
- **Satu jendela, bukan dua.** Dulu kapsul W ENGINE (tengah atas) dan tombol AICC (jendela melayang tersendiri) berdiri sendiri-sendiri. Kini hanya ada kapsul W ENGINE; tombol AICC pindah ke dalam kolomnya (`OverlayService`: `showDock`/`hideDock`/`reclampDock` dihapus, diganti `setExpanded`, `buildBody`, `refreshDock`).
- **Tertutup**: kapsul sama seperti sebelumnya (sinyal, nama perangkat, dBm, kecepatan unduh/unggah, batang sinyal beranimasi halus), tetap di tengah atas dan tetap hidup tiap detik. **Terbuka** (ketuk kapsul): kapsul menjadi kepala kolom (`WEngineView.embedded`), di bawahnya daftar rincian (Jaringan, Sinyal, Unduh, Unggah, Perangkat, Lokasi tiruan, lalu baris tambahan dari WRT), tombol AICC, dan baris "Atur ukuran" / "Tutup". Tutup: ketuk kepala, "Tutup", atau ketuk di luar kolom.
- **Tombol AICC di dalam kolom**: logo AiC-C berputar + "Buka asisten AI / Diminta PIN dulu". Alurnya tidak berubah (`DockRule.tap`: PIN → chat; ketuk lagi saat terbuka = tutup dan kunci, teksnya jadi "Tutup AICC"). Aturan tampil tetap `DockRule.visible` (AI menyala dan WRT tidak di depan). Kolom ditutup otomatis saat AICC dibuka supaya tidak menutupi PIN/chat. Logo hanya berputar selama kolom terbuka dan tombol tampil (hemat baterai).
- **Ukuran ala crop** ("Atur ukuran"): lapisan `CropFrameLayout` menggambar bingkai, garis bantu sepertiga, siku oranye di empat sudut, dan pegangan di tengah tiap sisi. Tarik sisi = ubah satu sisi, tarik sudut = dua sisi, tarik tengah = pindah; angka ukuran (dp) tampil di tengah, ada tombol Reset dan Selesai. Ukuran/posisi disimpan (`OverlayState.panelBox`, dp) dan dipakai saat kolom dibuka lagi; Reset kembali ke 320 x 380 dp di tengah atas. Batas terkecil 260 x 220 dp (di bawah itu tombol bawah terpotong), terbesar seukuran layar pakai; kolom ditarik masuk lagi setelah layar diputar.
- **Animasi tutup** (`OverlayService.collapseAnimated`, 300 ms): isi kolom memudar di 45% awal, sementara jendela menyusut dan bergeser ke bentuk dan tempat kapsul (tengah atas) dengan kurva lambat di ujung. Lalu kapsul "mendarat": membesar 7% dan memantul kembali (overshoot), dengan kilau oranye di tepinya yang memudar 650 ms (`WEngineView.pulse`). Animasi buka tetap yang lama (memudar + tumbuh dari atas, 160 ms). Dilewati bila "Hapus animasi" Android aktif, dan saat tutup dipicu pembukaan AICC (supaya tidak berebut perhatian). Ketukan saat animasi tutup berjalan diabaikan.
- **Logika murni, bisa diuji**: `PanelBounds.kt` (`drag`, `fit`, `hit`, `defaultBox`, `encode/decode`) dengan `PanelBoundsTest.kt` (17 kasus).
- **Perilaku yang berubah**: tombol AICC tidak bisa lagi digeser sendiri (ikut kolom); posisi panel AICC kiri/kanan kini mengikuti letak kolom (tertutup = kiri).
- **Catatan jujur**: sandbox tidak punya kompiler Kotlin, Android SDK, atau Flutter, jadi **belum dikompilasi, belum dicoba di HP, dan `PanelBoundsTest` belum dijalankan** (hitungan angkanya sudah dicek manual). Kurung/kurawal sudah dicek seimbang. Teks Pengaturan Dart ("W Engine otomatis", izin Overlay) tidak diubah.
- **Uji dulu**: (1) kapsul tetap tampil di tengah atas dan angka kecepatan bergerak; (2) ketuk kapsul: kolom terbuka, kepala tetap hidup, daftar rincian terisi; (3) ketuk kepala/"Tutup"/di luar kolom: menutup; (4) di luar WRT dengan AI menyala: tombol AICC muncul di kolom, ketuk → kolom menutup → PIN → chat; buka kolom lagi: tombol bertuliskan "Tutup AICC"; (5) di dalam WRT: tombol AICC tidak ada di kolom; (6) "Atur ukuran": tarik tiap sisi dan sudut, tarik tengah, tekan Selesai, tutup lalu buka lagi (ukuran harus sama), tekan Reset; (7) putar layar saat kolom terbuka; (8) matikan overlay dari notifikasi: kolom dan PIN/chat ikut hilang; (9) `./gradlew testDebugUnitTest` untuk `PanelBoundsTest` dan `DockRuleTest`.

## Baru: perencanaan lentur (poin 6) dan satu logika agen (poin 7), belum dikompilasi
- **Macet tidak langsung berhenti.** Layar tidak berubah 3 aksi, aksi sama berulang, halaman bolak-balik, atau nomor elemen salah 3x kini memicu *susun ulang cara kerja* (maks 2x per tugas): model menerima petunjuk satu kali berisi cara yang sudah buntu dan jalur lain yang bisa dicoba (elemen lain, gulir, back, `open_app`), dan Mode Visual melampirkan tangkapan layar. Baru setelah jatah habis agen berhenti, dengan catatan "sudah disusun ulang Nx". Susun ulang hanya anjuran ke model: kartu rencana, cakupan, dan persetujuan per langkah tidak berubah, jadi langkah di luar rencana tetap ditolak.
- **Batas langkah bisa diperpanjang sekali.** Sampai batas (20, Pro 60) bila 3 dari 4 langkah terakhir berhasil dan mengubah layar, batas naik +10 (Pro +20). Stepper, cincin tombol Stop, dan spanduk ikut angka baru (`AgentRun.extendTotal`, `AiAgent.stepLimit`).
- **Rencana tidak lagi dipatok 8 langkah.** Gratis 8, Pro 12; prompt meminta lebih sedikit bila tugasnya sederhana.
- **Satu kebijakan, dua agen.** `AgentPolicy.kt` (Kotlin) dan blok kebijakan di `agent_core.dart` (Dart) berisi angka, deteksi macet, dan teks susun ulang yang sama. Kotlin kini memakai `detectStall` yang sama dengan Dart (termasuk deteksi bolak-balik A-B-A-B yang tadinya hanya ada di Dart). Agen Dart memakai batas Pro, perpanjangan, dan 3 jawaban tidak valid seperti Kotlin (tadinya 2), alias aksi disamakan, dan aturan 8 (jangan ulangi aksi yang tidak mengubah halaman) ditambahkan ke prompt web.
- **Status izin tidak lagi terpisah.** Penyebab nyata: menu AICC native bisa mematikan mode otomatis, tetapi Flutter tidak membacanya dan `pushAiConfig` menimpanya kembali. Kini `aiState` mengirim `agentAuto` dan `pro`, dan `AppState._adoptNativeAgentState` mengikuti native (juga saat app mulai, sebelum `pushAiConfig`).
- **Penjaga agar tidak menyimpang lagi**: `test/agent_parity_test.dart` membaca kode Kotlin dan gagal bila angka, kata berisiko, alias, teks susun ulang, aturan prompt, atau sinkron izin berbeda. Tes perilaku: `test/agent_recovery_test.dart` dan `AgentPolicyTest.kt`.
- **Belum disatukan**: lapisan jaringan. Agen Kotlin memakai `AiHttp` (stream, tool-calling, provider cadangan), agen Dart masih memakai `_callModel` sendiri dan pengurai teks `parseAgentAction`.
- **Uji dulu**: `flutter test test/agent_parity_test.dart test/agent_recovery_test.dart test/agent_stall_test.dart` dan `./gradlew testDebugUnitTest` (`AgentPolicyTest`, `AgentRunTest`, `AiAccessTest`). Di perangkat: (1) beri tugas di layar yang macet (mis. tombol tanpa label) dan lihat baris "↻ Macet … menyusun ulang" sebelum agen berhenti. (2) Matikan mode otomatis dari menu AICC, buka WRT: saklar otomatis di Pengaturan ikut mati. (3) Tugas panjang yang terus maju: muncul "⏩ batas diperpanjang".

# WRT — Wireless Rooted Tool (Flutter) v1.29.0
## Baru: AICC di luar WRT, satu tombol → PIN → chat (belum dikompilasi)
- **Satu tombol, satu fungsi.** Di luar WRT hanya ada tombol AICC (logo AiC-C berputar, bisa digeser). Ketuk tombol itu tidak lagi membuka chat Kopilot; tidak ada tab Kopilot dan tidak ada pilihan profil.
- **Alur ketuk**: AICC → layar PIN (belum punya PIN: buat dan ulangi PIN 4–8 digit; 5 kali salah = terkunci 30 detik) → kolom chat AICC beserta fungsinya (tugas cepat, ganti model, 🕘 Riwayat, 📜 Log, ⚙ pengaturan, kartu cakupan dan rencana, persetujuan per langkah). Ketuk tombol lagi atau ✕ = tutup dan kunci; ketukan berikutnya meminta PIN lagi.
- **Kode**: `OverlayService.onAiTap` dan `openAiccMenu` kini mengikuti aturan murni `DockRule.tap` (tutup bila terbuka, PIN bila sesi baru, chat bila sesi masih terbuka). Tab Kopilot disembunyikan di luar WRT lewat `profileTabs(showKopilot)` yang diisi `DockRule.kopilotTabVisible(NativeEvents.appInForeground)`, di `AiPanel` (chat AICC) dan `AiDrawer` (PIN dan pengaturan). `openCopilot()` kini selalu membuka WRT (Kopilot hidup di dalam aplikasi), dan panel Kopilot melayang (`aiPanel`) dihapus dari `OverlayService`; mode Kopilot di kelas `AiPanel` masih ada di kode tetapi tidak dibuka dari mana pun.
- **Sekalian dirapikan**: layar PIN/pengaturan AICC kini ikut ditutup saat overlay dihentikan (notifikasi "Tutup") atau saat AI dimatikan, tadinya bisa tertinggal di layar. `openAiccMenu` tidak membuka chat di atas layar pengaturan yang sedang tampil.
- **Di dalam WRT tidak berubah**: tombol melayang tetap tersembunyi; orb AI → sheet Kopilot → AICC → PIN → chat. Panel AICC yang dibuka dari dalam WRT tetap punya tab Kopilot/AICC.
- Teks saklar Pengaturan "Tombol melayang (W Engine & AI)" disesuaikan ("satu tombol AICC … ketuk → PIN → kolom chat").
- **Tes**: `DockRuleTest` jadi 8 kasus (tombol tampil/hilang, tab Kopilot, alur ketuk). Aturan murni di `DockRule` dikompilasi dan dijalankan terpisah dengan kompiler Kotlin (8 dari 8 lulus). `OverlayService`, `AiPanel`, `AiDrawer`, `AiUi` hanya diperiksa sintaksnya (tanpa galat penguraian) karena sandbox tidak punya Android SDK atau Flutter, jadi **belum dikompilasi penuh dan belum dicoba di HP**.
- **Uji dulu**: (1) di luar WRT hanya ada satu tombol logo AICC; ketuk → langsung layar PIN, bukan chat Kopilot. (2) Pertama kali: buat PIN, ulangi, terbuka → kolom chat AICC; header hanya memuat satu tab AICC, ⚙, 🗑, ✕. (3) Ketuk tombol lagi saat chat terbuka: menutup; ketuk lagi: PIN diminta lagi. (4) PIN salah 5 kali: terkunci 30 detik. (5) ⚙ → pengaturan → ← kembali ke chat tanpa PIN lagi; ✕ di pengaturan mengunci. (6) AICC masih NONAKTIF (bawaan): kirim tugas → tombol "▶ Nyalakan AICC dan jalankan". (7) Masuk WRT: tombol hilang; orb AI → AICC → PIN → chat dan tab Kopilot masih ada dan membuka sheet Kopilot. (8) Buka layar PIN lalu matikan overlay dari notifikasi: layar PIN ikut hilang. (9) `./gradlew testDebugUnitTest` untuk `DockRuleTest`.

## Baru: chat AICC bisa diketik, kolom lebih lega (perbaikan 3, belum dikompilasi)
- **Penyebab kolom tulis tidak bisa diketik**: jendela overlay sengaja `FLAG_NOT_FOCUSABLE` (agar aplikasi di bawahnya tidak terganggu) dan harus dibuat fokus saat kolom disentuh, kalau tidak keyboard tidak pernah muncul. Syaratnya salah: memeriksa `v.isFocusable` (fokus tampilan, selalu `true` untuk `EditText`), bukan fokus jendela, jadi jendela tidak pernah dibuat fokus. Kini `AiPanel.enableTyping` memakai `windowFocusable`, dan `focusInput` mengulang permintaan keyboard sampai sistem memberi fokus (fokus jendela baru datang sesaat setelah flag berubah). Berlaku untuk kolom chat Kopilot dan AICC, serta kolom PIN di kartu persetujuan.
- **Kolom chat AICC setinggi layar penuh saat idle** (tadinya 64% tinggi layar). Saat agen bekerja kolom tetap mengecil jadi strip supaya layar yang dikendalikan terlihat.
- **Layar pendek + sedang mengetik**: chip tugas cepat dan baris model AICC disembunyikan sementara (`applyCompact`), supaya daftar pesan dan kolom tulis lega.
- **Catatan jujur**: belum dikompilasi dan belum dicoba di perangkat. Perilaku keyboard overlay bisa berbeda antar merek HP, jadi uji di HP sungguhan.
- **Uji dulu**: (1) buka AICC (PIN), ketuk kolom "Tulis tugas…": keyboard muncul dan bisa mengetik; (2) kirim tugas: keyboard menutup dan kolom mengecil jadi strip, selesai: kolom kembali penuh; (3) hal yang sama di Kopilot overlay (di luar WRT) dan di kolom PIN kartu persetujuan; (4) putar layar saat keyboard terbuka.

## Baru: tombol AI melayang dan AICC (perbaikan 1 dan 2, belum dikompilasi)
- **Di dalam WRT tombol AI melayang disembunyikan; di luar WRT muncul.** Hanya tombolnya yang disembunyikan (`DockRule.visible`, dipakai `OverlayService.refreshDock`). `MainActivity` memberi tahu service saat WRT pindah depan atau belakang (`OverlayService.onForegroundChanged`), jadi tombol langsung muncul atau hilang, tidak menunggu detak 1 detik.
- **Di dalam WRT, AICC tetap bisa dipakai lewat orb AI di kanan layar**: orb → sheet Kopilot → AICC → PIN → obrolan AICC. Panel AICC yang sedang terbuka tidak ikut ditutup saat tombol melayang disembunyikan. Bila overlay belum hidup, pesan galatnya kini menyebut saklar yang benar ("Tombol melayang (W Engine & AI)" di Pengaturan).
- **Ketuk tombol AI melayang = langsung kolom chat.** Layar pilihan profil ukuran penuh (`AiChooser.kt`) dihapus. AICC dibuka dari tab AICC di atas kolom chat, lewat PIN.
- **Ikon tombol melayang = logo AICC beranimasi** (`AiccIconView`, 104 x 36 dp, ukuran sama dengan saklar AICC di panel): bingkai oranye berputar dan logo berdenyut terus.
- **Kolom profil lebih kecil**: tab Kopilot/AICC kini selebar isinya (tidak memenuhi lebar header), ikon 28 dan 22 dp, tinggi 40 dp.
- **Kolom kode PIN AICC lebih ringkas**: gembok 60 dp, logo 30 dp, titik PIN 18 sp, tombol keypad 48 dp.
- **Tes baru**: `DockRuleTest` (tombol tampil di luar WRT, hilang di dalam WRT dan saat AI mati).
- **Catatan jujur**: belum dikompilasi. Sandbox tidak punya Flutter atau Android SDK, jadi `flutter analyze`, `flutter test`, dan `./gradlew testDebugUnitTest` belum dijalankan.
- **Uji dulu**: (1) buka WRT, tombol AI melayang tidak ada; pindah ke aplikasi lain, muncul logo AICC berputar; kembali ke WRT, hilang lagi. (2) Di dalam WRT: orb AI di kanan → AICC → PIN → obrolan AICC terbuka dan tidak menutup sendiri. (3) Di luar WRT: ketuk tombol melayang, kolom chat langsung terbuka tanpa layar pilihan; tab AICC memunculkan PIN. (4) Cek ukuran tab profil dan keypad PIN di layar pendek.

## Baru: saran UI 8 dan 9 disisir menyeluruh (belum dikompilasi)
- **Sentuh minimal 48 dp** kini juga untuk: tombol "Ganti model", chip perbaikan galat, daftar dan tombol Batal pemilih model, chip konteks yang bisa diketuk, serta di menu AICC: tombol biasa, tombol kecil (pill, miniButton), dan tombol keypad PIN (56 dp).
- **Emoji selalu bersama kata**: baris log satu-baris di strip kerja kini memuat kata status ("⏳ Berjalan", "✅ Berhasil", "❌ Gagal", "⏭ Dilewati") sebelum teks langkah, sama dengan log penuh.
- Uji dulu: ketuk tiap chip dan tombol kecil di layar kecil (tidak ada yang sulit kena), lalu lihat baris log strip saat agen jalan.

## Baru: penyempurnaan saran UI 1 dan 3 (belum dikompilasi)
- **Menu AICC (PIN dan pengaturan) kini bottom sheet**: naik dari bawah seperti panel AICC (85% tinggi area pakai), menurut setelan "hapus animasi". Kopilot tetap dari samping.
- **Hentikan di pojok kanan atas strip kerja**, sejajar dengan judul, sama dengan tombol mengambang StopFab; bukan lagi di dasar dekat area ketik. Teks "⏹ Hentikan", tinggi minimal 56 dp.
- **StopFab punya penahan 300 ms** sejak muncul; ketukan yang jatuh dalam jeda itu diabaikan.
- Sisa kode batang kemajuan (`track`/`fill`) dibersihkan dari AiPanel.
- Uji dulu: buka menu AICC dengan dock di kiri dan kanan (harus naik dari bawah), tugas AICC dengan log dibuka (Hentikan tetap di pojok kanan atas), ketuk StopFab segera setelah muncul.

## Baru: saran UI 3 dan 4, Hentikan anti-salah-ketuk dan kartu persetujuan mudah dipindai (belum dikompilasi)
- **Hentikan tidak bergeser**: (posisi lama di dasar panel sudah diganti, lihat "penyempurnaan saran UI 1 dan 3": kini di pojok kanan atas strip kerja, label "⏹ Hentikan"). Terlihat hanya saat agen bekerja.
- **Penahan 300 ms**: ketukan pada tombol itu diabaikan selama 300 ms sesudah tata letak berubah (agen mulai, log dibuka/ditutup), supaya sentuhan yang meleset saat layar bergeser tidak menghentikan tugas. Di luar jendela itu satu ketukan langsung menghentikan, tanpa konfirmasi. Tombol mengambang StopFab, tombol volume, dan notifikasi tidak diubah.
- **Kartu persetujuan**: baris aksi kini tebal 15 sp tepat di bawah chip tingkat (🟢🟡🔴); penjelasan tingkat hanya untuk 🟡/🔴; tombol Lewati dan Setujui 56 dp, teks 17 sp. Pratinjau sebelum/sesudah **dilipat** untuk 🟢/🟡 ("▸ Lihat sebelum dan sesudah") dan **selalu terbuka** untuk 🔴.
- Uji dulu: buka dan tutup log berulang sambil mengetuk HENTIKAN cepat (tidak boleh terpicu dalam 300 ms), cek HENTIKAN di layar pendek dan layar diputar, kartu 🔴 (pratinjau terbuka, PIN/sidik jari tetap jalan), dan pembaca layar pada tombol lipat pratinjau.

## Baru: saran UI 1 dan 2, pola buka dan strip kerja ringkas (belum dikompilasi)
- **Satu pola buka**: Kopilot (Tanya) tetap meluncur dari sisi tombol AI. AICC (Kerjakan) kini selalu **naik dari bawah** (260 ms) dan menutup turun ke bawah (200 ms), sama dengan strip kerjanya. Di `AiPanel`: animasi buka dan tutup dibedakan menurut `aiccMode`.
- **Strip kerja ringkas**: batang kemajuan di strip dihapus (stepper sudah menunjukkan hal yang sama; batang tipis di spanduk layar tetap ada). Judul dan hitungan sudah satu baris ("Langkah 3 dari 8 · ✅ 2 · ❌ 1 · ⏭ 0"). Tinggi strip turun dari 330 ke 290 dp (430 dp bila log dibuka).
- Uji dulu: buka dan tutup AICC dengan dock di kiri dan kanan (harus selalu dari bawah), buka Kopilot (harus dari samping), dan cek strip kerja di layar pendek: tombol Hentikan (pojok kanan atas strip) harus tetap terlihat.

## Baru: AICC "Sesudahnya" (Poin 3, belum dikompilasi)

Kartu **📋 Ringkasan hasil** muncul di panel begitu agen berhenti, dengan tombol **↩ Urungkan** per langkah.

- **Isi ringkasan** (`AiPanel.showRunSummary`): hitungan ✅ selesai / ❌ gagal / ⏭ dilewati, lalu tiga bagian: **🔧 Diubah** (langkah selesai bertingkat 🟡/🔴), **⏭ Dilewati** (ditolak, dicoret dari rencana, atau tidak disetujui), **❌ Gagal**. Langkah 🟢 yang selesai dirangkum satu baris. Setiap baris memuat nomor, tingkat akses, dan hasil singkatnya. Dibuat dari `AiAgent.trace` (`RunSnapshot.changedSteps`, `skippedSteps`, `failedSteps`).
- **↩ Urungkan per langkah**: dipakai bila langkah itu membuat cadangan di tong WRT, yaitu `trash_group` dan perintah `shell` yang menulis/menghapus (tingkat 🟡). `AiAgent` mencatat entri tong sebelum dan sesudah langkah (`CleanupTrash.names`); selisihnya disimpan lewat `AgentRun.setUndo`. Tombol memanggil `CleanupTrash.undo`: berkas yang dipindah kembali ke asalnya (diberi akhiran angka bila lokasinya sudah terisi), sedangkan cadangan berkas yang ditimpa/dihapus perintah menimpa kembali berkas asal. Penimpaan memakai berkas sementara lalu `renameTo`, sehingga galat di tengah jalan tidak merusak berkas asli.
- **↩ Urungkan semua** muncul bila ada dua langkah atau lebih yang bisa diurungkan. Hasil per langkah ditampilkan di tombol (✓ Diurungkan, atau Coba lagi bila sebagian gagal) dan sebagai gelembung. Entri yang sudah dipulihkan tidak diproses dua kali.
- **Tidak bisa diurungkan di sini**: pasang APK (🔴), hapus foto lewat dialog sistem (🔴), dan perubahan di layar pengaturan. WRT tidak punya cadangan untuk itu, jadi kartu menyebutkannya ("N langkah yang diubah tidak punya cadangan") dan tidak menampilkan tombol palsu.
- Tombol terikat ke catatan tugas yang baru selesai, jadi tetap benar walau tugas baru dimulai. Ringkasan hanya hidup selama panel terbuka; cadangannya sendiri tetap ada di tong WRT (menu AICC → Isi tong WRT).
- Tes: `AgentRunTest` bertambah dua kasus (pengelompokan ringkasan, pembukuan urungkan). Logika `AgentRun` dikompilasi dan diperiksa terpisah; `AiPanel`, `AiAgent`, `Cleanup` belum dikompilasi. `CleanupTrash.undo/restore` belum ada tes karena butuh `Context` (uji di perangkat).
- **Uji dulu**: (1) pindahkan satu kelompok Unduhan ke tong lewat agen, lalu ↩ Urungkan: berkas kembali, entri hilang dari tong; (2) `/sh` yang menimpa berkas sandbox lalu Urungkan: isi lama kembali; (3) buat berkas dengan nama yang sama di lokasi asal lalu urungkan pemindahan: harus jadi "nama (1)"; (4) tekan Urungkan dua kali cepat: tidak ada galat; (5) langkah dilewati dan gagal tampil di bagian yang benar; (6) mulai tugas baru lalu tekan Urungkan di kartu lama; (7) `./gradlew testDebugUnitTest`.

## Baru: AICC "Saat memperbaiki" (Poin 2, belum dikompilasi)

Tampilan saat agen AICC bekerja. Hanya tampilan dan pencatatan; aturan cakupan, tingkat akses, dan persetujuan tidak berubah.

- **Sorotan di layar** (`overlay/AgentVisual.kt`): elemen yang akan disentuh dibingkai kotak berkedip, berwarna tingkat akses (🟢 hijau, 🟡 kuning, 🔴 merah). Begitu aksi selesai, kotak berhenti berkedip, jadi hijau (berhasil) atau merah (gagal) ~0,8 dtk, lalu memudar (`AgentVisual.result`). Aksi tanpa elemen di layar (pindai Unduhan, tong WRT, hapus foto, pasang APK, shell, status perangkat, daftar aplikasi) menampilkan **kartu berkas** berkedip di bawah spanduk. Spanduk kini berbunyi "langkah 3 dari 8" dan punya batang kemajuan tipis. Lapisan tetap tidak bisa disentuh.
- **Kartu mengecil jadi strip**: strip bawah saat agen bekerja (tinggi 330 dp, 470 dp bila log dibuka, maksimum 85% layar) dan agak transparan (alfa 0,94) supaya layar di belakangnya terbaca.
- **Stepper** (`overlay/RunViews.kt`, `StepperView`): "Langkah 3 dari 8 · ✅ 2 · ❌ 1 · ⏭ 0" dengan 7 sel yang mengikuti langkah berjalan. Tiap langkah ⏳ (berkedip) lalu ✅ atau ❌; ⏭ bila dilewati atau ditolak. Langkah yang belum mulai berupa lingkaran kosong bernomor.
- **Log langsung**: satu baris per aksi ("12:01:07 ✅ 3. 🟢 Ketuk [4] ... → Diketuk [4]."). Ikon baris berubah saat aksi selesai; baris yang menunggu izin diberi "· menunggu izin". Tertutup = satu baris terbaru; **ketuk baris itu untuk membuka log penuh** (digulir, otomatis ke bawah).
- **Tombol Hentikan besar**: merah, tinggi minimal 56 dp, teks "⏹ Hentikan" 14 sp, di pojok kanan atas kartu progres sehingga tetap terlihat saat log terbuka. Tombol mengambang StopFab diperbesar dari 54 ke 64 dp dan tetap muncul walau panel ditutup.
- **Model data murni** (`overlay/AgentRun.kt`): `AgentRun` mencatat langkah dan log; `AiAgent.trace` diganti baru tiap tugas dan diisi di setiap titik keputusan (`begin`, `describe`, `note`, `finish`, `closeOpen`). `AgentRun.classify` menilai teks hasil aksi menjadi ✅ atau ❌. Langkah yang masih ⏳ saat agen berhenti ditutup otomatis (❌ bila berhenti karena galat, ⏭ bila dihentikan).
- Perubahan antarmuka: lambda `onAct` di `AiAgent` kini membawa `AiTier` sebagai argumen keempat; ada dua callback baru, `onRunUpdate` dan `onResult`. Pemanggil lain (hanya `AiPanel.agentObj`) sudah disesuaikan.
- Tes baru: `AgentRunTest.kt` (8 kasus: peralihan ⏳→✅/❌, satu baris per aksi, catatan menunggu izin, `closeOpen`, `onChange`, `classify`, batas log). Logika `AgentRun` sudah dikompilasi dan diperiksa terpisah dengan kompiler Kotlin; file tampilan (`AgentVisual`, `RunViews`, `AiPanel`, `AiAgent`) **belum dikompilasi** karena sandbox tidak punya Android SDK.
- Batas yang masih ada: "langkah N dari M" memakai batas langkah (20 gratis, 60 Pro), bukan jumlah langkah di kartu rencana, karena satu langkah rencana bisa memakai beberapa aksi. ✅/❌ dinilai dari teks hasil aksi; aksi yang "berhasil" tetapi tidak berefek tetap ✅ (peringatan "layar TIDAK berubah" masuk ke teks log).
- **Uji dulu**: (1) jalankan tugas dengan beberapa ketukan: kotak berkedip harus pas di elemen, lalu hijau; (2) ketuk elemen yang sudah hilang: kotak merah dan ❌; (3) `scan_cleanup` / `install_apk`: kartu berkas muncul; (4) tekan baris log, log terbuka, tombol HENTIKAN tetap terlihat; (5) tekan HENTIKAN saat menunggu izin: langkah ⏭, stepper tidak menggantung; (6) layar pendek dan layar diputar saat log terbuka; (7) `./gradlew testDebugUnitTest` untuk `AgentRunTest`.
- Poin 3 sudah dikerjakan (lihat bagian "Sesudahnya" di atas).

## Baru: AICC "Sebelum membaca atau mengubah" (Poin 1, belum dikompilasi)
Poin 2 dan Poin 3 sudah dikerjakan (lihat bagian "Saat memperbaiki" dan "Sesudahnya" di atas). Belum dikompilasi dan belum dilihat di perangkat (sandbox kerja tidak punya Flutter, Kotlin, atau Android SDK). Brace dan referensi sudah diperiksa manual.

**Alur tiap tugas AICC:** tulis tugas → kartu cakupan → kartu rencana → agen jalan, tiap langkah yang mengubah sesuatu lewat kartu persetujuan. Alur ini juga dipakai Mode Kerjakan di panel Kopilot (satu pintu: `AiPanel.runAgentTask`).

**1. Kartu cakupan** (`AiPanel.beginScopeFlow`, `overlay/AiAccess.kt`)
- Empat kartu centang: **Unduhan** (termasuk galeri foto, karena pindai galeri memakai izin yang sama), **APK terpasang**, **Pengaturan HP**, **Sistem (baca saja)**. Pilihan terakhir diingat (`AiPrefs.scopes`), tetapi kartunya muncul di setiap tugas. Bawaan: tidak ada yang dicentang.
- Cakupan ditegakkan di `AiAgent`, bukan di prompt: aksi yang butuh cakupan yang tidak dicentang ditolak otomatis ("🚫 Di luar cakupan"), AI diberi tahu, dan tiga penolakan membuat agen berhenti. Pemetaan aksi → cakupan ada di `AiAccess.requiredScopes` (mis. `install_apk` butuh Unduhan **dan** APK; ketuk di layar pengaturan butuh Pengaturan HP; `getprop/uname/id/df` butuh Sistem).
- Perintah `/sh` yang diketik sendiri oleh pengguna tidak melewati kartu cakupan (itu perintah pengguna, bukan AI).

**2. Tiga tingkat akses** (`AiAccess.tierOf`)
- 🟢 **Baca saja**: pindai Unduhan/galeri, daftar aplikasi, status perangkat (aksi `READ_ONLY_NO_ASK`) jalan langsung bila rencana sudah disetujui, tanpa ditahan Mode Ketat satu per satu. Mode Pengaturan tetap menahan semuanya. Perintah sandbox baca-saja, buka layar pengaturan/info aplikasi, dan navigasi layar berlabel 🟢 tetapi tetap memakai aturan persetujuan lama (perintah shell, buka pengaturan, dan Mode Ketat tetap bertanya); 🟢 di sana hanya label risiko.
- 🟡 **Ubah + cadangan**: pindah ke tong, pulihkan dari tong, perintah sandbox yang menulis (`rm mv cp mkdir touch`), dan ketuk/isi yang kena kata sensitif. Selalu minta persetujuan, juga saat mode otomatis menyala. Cadangan otomatis ke tong WRT: `trash_group` memang memindahkan ke tong; untuk perintah sandbox `rm/mv/cp`, berkas yang akan tertimpa atau hilang disalin dulu ke tong lewat `CleanupTrash.backup` (asal tidak disentuh). Cadangan gagal = perintah dibatalkan. Ketuk "sensitif" di aplikasi pihak ketiga ditandai 🟡 tetapi TIDAK punya cadangan (WRT tidak bisa mencadangkan isi aplikasi lain); ia memakai aturan sidik jari lama (`bioRisky`).
- 🔴 **Sistem**: `install_apk`, `delete_photos`, `quick_settings`, serta ketuk/isi di layar pengaturan/izin/pemasang dan aplikasi gerbang (Play Store, SystemUI). Keputusan yang perlu kamu tinjau: `delete_photos` dan perubahan di layar pengaturan diberi 🔴, bukan 🟡, karena tidak ada cadangan yang bisa dibuat WRT (hapus foto lewat dialog sistem permanen). Tiap langkah wajib sidik jari/kunci layar **atau** PIN AICC, tidak bisa dimatikan lewat saklar sidik jari. Bila keduanya tidak tersedia (tanpa biometrik dan PIN belum dibuat), langkah merah dilewati (gagal tertutup).

**3. Kartu rencana** (`overlay/AiPlanner.kt`, `AiPanel.showPlanCard`)
- Satu panggilan model menyusun 2–8 langkah berurutan. Label risiko tiap langkah dihitung lokal dari jenis langkahnya (`PlanKind`), bukan dari jawaban model.
- Ketuk langkah untuk mencoretnya (garis coret), tombol **Mulai (N)** menghitung langkah aktif. Langkah di luar cakupan atau butuh Mode Pengaturan tampil redup dengan "⛔ …" dan tidak bisa dipilih.
- Rencana ikut ditegakkan: aksi berjenis yang dicoret ditolak, dan aksi 🟡/🔴 yang tidak ada di langkah aktif juga ditolak. Aksi baca-saja di luar rencana dan navigasi layar biasa tetap boleh. Rencana dimasukkan ke prompt tiap giliran.
- Penyusunan rencana gagal (jaringan, key, JSON rusak): tombol **Coba lagi** atau **Lanjut tanpa rencana** (cakupan tetap berlaku).

**4. Pratinjau perubahan** (`overlay/AiPreview.kt`, `AiPanel.showApproval`)
- Kartu persetujuan memuat tingkat (🟢🟡🔴 berbingkai warna), kolom **SEBELUM** dan **SESUDAH** berdampingan, tombol **Lewati** dan **Setujui**. Pratinjau ada untuk pindah/pulihkan tong, hapus foto, pasang APK, perintah sandbox, buka pengaturan/info aplikasi/aplikasi/tautan, ketuk/isi/Enter. Untuk aksi tanpa perubahan layak pratinjau (gulir, kembali) kartu tampil tanpa kolom.
- Pratinjau menggambarkan akibat berdasarkan keadaan sekarang (nama berkas, ukuran); untuk ketuk di aplikasi lain ia hanya bisa menyebut elemen yang diketuk, bukan hasilnya.

**Berkas:** baru `AiAccess.kt`, `AiPlanner.kt`, `AiPreview.kt`, `src/test/.../AiAccessTest.kt` (JUnit; `build.gradle` menambah `testImplementation` junit dan org.json). Diubah `AiAgent.kt` (penegakan, callback persetujuan jadi `ApprovalRequest`, `start(task, plan)`), `AiPanel.kt`, `AiPrefs.kt`, `Cleanup.kt` (`CleanupTrash.backup`, helper pratinjau), `ShellSandbox.kt` (deteksi tulis + cadangan).

**Uji dulu:** (1) tugas pertama: kartu cakupan muncul kosong, Lanjut tanpa centang ditolak; (2) centang hanya Sistem lalu minta "bersihkan Unduhan": aksi `scan_cleanup` harus ditolak; (3) coret satu langkah lalu pastikan jenisnya ditolak agen; (4) `/sh rm file` di sandbox: kartu 🟡 dengan pratinjau, lalu cek berkas muncul di Isi tong WRT; (5) langkah 🔴 dengan sidik jari, dengan "Pakai PIN AICC", PIN salah 5x (kunci 30 dtk), dan di perangkat tanpa biometrik + PIN belum dibuat; (6) kartu persetujuan di strip AICC saat agen bekerja (tinggi 250 dp, kartu pratinjau panjang harus bisa digulir); (7) layar pendek dan putar layar saat kartu rencana terbuka; (8) `./gradlew testDebugUnitTest` untuk `AiAccessTest`.

## Baru: Shell digabung ke Copilot dan AICC, menu [AI] ukuran penuh (belum dikompilasi)
Langkah 2. Belum dikompilasi dan belum dilihat di perangkat (sandbox kerja tidak punya Flutter atau Android SDK). Brace dan referensi sudah diperiksa manual.

**Shell dihapus sebagai tombol/layar**
- Dihapus: `lib/screens/shell_screen.dart`, kartu "Shell sandbox" di layar Fitur, tombol "Shell" di sheet Kopilot. Layanan `lib/services/shell_sandbox.dart` tetap, aturannya tidak berubah.

**Shell di Copilot (Flutter dan overlay)**
- Chat Kopilot Flutter (`copilot_sheet.dart`): ketik `/sh perintah` (mis. `/sh ls -la`) atau `/sh` diikuti kalimat biasa (AI menyusun SATU perintah; butuh Kopilot AI + Mode Agen + API key, seperti dulu). Perintah divalidasi `checkCommand`, kuota sandbox dicek, lalu SELALU muncul dialog persetujuan sebelum jalan. Hasil tampil sebagai balasan di chat dan masuk log/riwayat seperti sebelumnya.
- Copilot overlay (di luar WRT, `AiPanel.kt`): `/sh perintah` langsung (tanpa penyusunan oleh AI), lewat kartu persetujuan langkah berisiko. Kalimat biasa ditolak dengan petunjuk memakai AICC atau Kopilot di dalam WRT.

**Shell di AICC**
- `overlay/ShellSandbox.kt` (baru): aturan yang sama dengan versi Dart (daftar izin 21 perintah, tanpa pipa/kutip/`$`/jalur absolut, kuota 200 berkas dan 10 MB, batas 10 detik dan 4000 karakter keluaran, folder `app_flutter/sandbox`, satu folder dengan Flutter).
- Agen AICC punya aksi `shell` (`{"action":"shell","text":"ls -la"}`). Perintah yang melanggar aturan ditolak otomatis; yang lolos SELALU minta persetujuan, juga saat Otomatis Penuh menyala (`AgentRisk`). Keluaran perintah dianggap data, bukan instruksi. `/sh perintah` juga bisa diketik langsung di chat AICC.

**Tombol [AI] dan dua profil**
- Ketuk [AI]: layar pilihan ukuran penuh (`overlay/AiChooser.kt`) meluncur dari sisi dock, berisi dua kartu: **Copilot** dan **AICC**. Mengetuk [AI] lagi atau ✕ menutupnya. Tab di dalam panel tetap bisa dipakai untuk pindah profil.
- **Copilot** membuka kolom chat seperti sebelumnya. **AICC** tetap lewat PIN.
- **AICC** sekarang kartu chat transparan yang mengambang di bagian bawah (lebar layar, tinggi 64%, latar agak transparan). Jendelanya tidak menutupi bagian atas layar, jadi seluruh isi layar tetap terlihat dan bisa disentuh. Saat agen bekerja, kartu mengecil jadi strip seperti sebelumnya.
- Chip tugas cepat di AICC: **Setting HP**, **APK**, **Web**, **Shell**. Mengetuknya mengisi kolom tulis dengan kerangka tugas; agen mengerjakan satu per satu dan langkah sensitif menunggu persetujuan.
- Uji dulu: ketuk [AI] di kiri dan kanan layar, pilih tiap profil, `/sh ls -la` di Kopilot Flutter, Kopilot overlay, dan AICC (harus selalu minta persetujuan), tugas AICC "perintah shell tidak valid" (harus ditolak otomatis), kartu AICC di layar pendek dan saat keyboard terbuka, serta putar layar.

## Konfigurasi provider AI
- Seluruh AI Flutter dan overlay Android memakai satu konfigurasi provider: **OpenAI GPT**, **Groq**, **Google Gemini**, atau **Cloudflare Worker/Workers AI**. Atur provider, API key, model, dan URL Worker di Pengaturan → Kopilot AI.
- API key tidak lagi ditanam di repo, `--dart-define`, atau APK. Key disimpan terenkripsi di perangkat; untuk mode Worker, gunakan URL HTTPS OpenAI-compatible milik Anda dan token Worker yang sesuai.
- Cloudflare Workers AI langsung membutuhkan URL yang menyertakan account ID; WRT menambahkan `/v1/chat/completions` bila URL hanya base URL. Worker khusus Anda harus menyediakan endpoint OpenAI-compatible yang sesuai.
- Kredensial OpenRouter lama dihapus saat migrasi agar tidak terkirim keliru ke provider lain; masukkan key baru untuk provider pilihan.
- Permintaan overlay Android native langsung ke host provider/Worker dan tidak memakai proxy WRT Web; provider eksternal memproses data sesuai kebijakan masing-masing.
- Referensi: [Groq OpenAI compatibility](https://console.groq.com/docs/openai), [Gemini OpenAI compatibility](https://ai.google.dev/gemini-api/docs/openai), [Cloudflare Workers AI OpenAI-compatible endpoints](https://developers.cloudflare.com/workers-ai/configuration/open-ai-compatibility/).

## Baru: Kopilot meluncur dari samping, bukan dari bawah (belum dikompilasi)
- Tombol AI di dock overlay: setelah memilih **Copilot**, panel meluncur dari sisi tempat tombol itu berada (kiri atau kanan), searah dengan menu AI. Sebelumnya panel naik dari bawah.
- Overlay (di luar WRT): panel `AiPanel` setinggi layar, lebar 82%, ditutup dengan tombol X. Panel meluncur keluar ke sisi yang sama.
- WRT Droid dan WRT Web: aksi `copilot_left` / `copilot_right` dari overlay dibuka sebagai panel samping (`showCopilotSheet(..., side: ...)`, lebar 90%, tombol tutup di header, ketuk area gelap di luar panel untuk menutup). Sebelumnya berupa lembar dari bawah (WRT Droid) atau dok bawah (WRT Web).
- Aksi `copilot` tanpa sisi tetap berarti lembar dari bawah, untuk kompatibilitas.
- Belum berubah: orb AI di dalam app (tombol di pojok bawah) dan dok yang menetap di bawah, seperti sebelumnya.
- **Catatan jujur**: belum dikompilasi dan belum dilihat di perangkat (sandbox tidak punya Flutter atau Android SDK). Uji dulu: tombol AI di sisi kiri dan kanan layar, panel tidak terpotong di layar pendek, keyboard tidak menutupi kolom ketik, dan panel tertutup dengan benar.

## Baru: urutan perbaikan AICC dan Copilot (belum dikompilasi)
Dikerjakan sesuai urutan yang disarankan. Cakupannya overlay (WRT Droid): menu AICC, panel Copilot, dan PIN. Kopilot Flutter (`lib/widgets/copilot_sheet.dart`) untuk butir 1–5 belum berubah; yang berubah hanya cara munculnya, lihat bagian di atas.

1. **Izin dan model.** Menu AICC menampilkan status tiap izin, masing-masing dengan tombol **Buka pengaturan** (`overlay/AiDrawer.kt`, `overlay/AiUi.kt`). Panel Copilot menampilkan nama model dan tombol **Ganti model**. Pilihannya dari `overlay/AiModelPresets.kt` dan disimpan lewat `AiPrefs.setModel`. Daftarnya sama dengan `lib/models/ai_model_presets.dart`.
2. **Tindak lanjut galat.** Setiap galat di Copilot dan setiap galat agen punya tombol yang sesuai: **Coba lagi**, **Ganti model**, atau **Buka pengaturan** (`fixesForModelError` dan `sayFromAgent` di `overlay/AiPanel.kt`). Galat yang dibatalkan pengguna tidak memunculkan tombol.
3. **Salin dan progres.** Setiap gelembung punya **📋 Salin**. Saat agen berjalan, kartu progres menampilkan "langkah N dari 20" dan tombol **⏹ Hentikan** (`AiAgent` memanggil `onStep` di setiap langkah).
4. **Tong dan persetujuan kelompok dari AICC.** Hasil **Pindai Unduhan** menampilkan setiap kelompok dengan tombol **Pindahkan ke tong**. Tombol itu butuh dua ketukan: ketuk, lalu konfirmasi (`Cleanup.trashGroupNow`, batas per tugas sama dengan `trash_group`). **Isi tong WRT** menampilkan berkas dengan tombol **↩ Pulihkan** untuk tiap berkas.
5. **Label aksesibilitas.** Tombol, PIN, gembok, dan kartu di menu AICC serta panel Copilot punya `contentDescription`. Teks yang dibacakan tanpa emoji (`spokenLabel`).

**Catatan jujur**
- Belum dikompilasi dan belum diuji di perangkat. Sandbox tidak punya Flutter dan Android SDK. Brace dan referensi fungsi sudah diperiksa manual.
- **Buka pengaturan** untuk "AI diaktifkan" dan "Mode Kerjakan" hanya membuka layar utama WRT. Pengguna perlu masuk sendiri ke Pengaturan → Kopilot AI.
- Menu AICC tetap dikunci PIN di setiap jalur, termasuk tombol **Buka menu AICC** dari panel Copilot.
- Uji dulu: buka menu AICC dari panel Copilot (PIN harus diminta), ganti model lalu kirim pertanyaan, paksa galat 401 (API key salah) dan 404 (model salah) lalu cek tombol tindak lanjutnya, pindahkan satu kelompok ke tong lalu pulihkan lewat AICC, dan tekan **⏹ Hentikan** saat agen menunggu persetujuan.

## Baru: menu geser AI dengan AICC berpin (belum dikompilasi)
- Ketuk tombol AI di dock: menu meluncur dari sisi dock (kiri jika dock di setengah kiri layar). Dua pilihan: **Copilot** (panel AI yang sudah ada) dan **AICC**.
- **AICC** dikunci PIN. PIN dibuat saat pertama kali dibuka: 4–8 digit, disimpan sebagai SHA-256 dengan salt (`overlay/AiPinLock.kt`). Setelah 5 kali salah, input dikunci 30 detik. Gerbang ini di dalam aplikasi, bukan pengaman terhadap pengguna dengan akses root.
- Gembok (`overlay/PadlockView.kt`) terbuka dengan animasi saat PIN benar dan bergetar saat salah. Setelah itu panel AICC muncul.
- Panel AICC: saklar AICC, Mode Ketat, Hentikan semua, riwayat, log terakhir, pindai Unduhan dan galeri (hanya membaca), isi tong WRT, status izin, dan kunci ulang. Menu ini dikunci lagi setiap ditutup.
- Ikon AICC punya lingkaran loading yang berputar di sekelilingnya, sama seperti gigi, hanya saat AICC aktif.
- Belum ada: ganti PIN dan pengaturan PIN dari luar menu. Saklar AICC di panel AI tidak tampil (kode tombolnya tidak pernah dibuat); saklar AICC ada di menu AICC.
- Belum dikompilasi dan belum diuji di perangkat.

## Baru: saklar AICC di Kopilot Flutter, sinkron dengan overlay (belum dikompilasi)
- Saklar **AICC** ada di atas sheet Kopilot (`lib/widgets/aicc_toggle.dart`), tampil terus.
- Nilainya disimpan di `AiPrefs` (native), sama dengan yang dibaca panel overlay. Mengubah salah satu langsung berlaku di keduanya. Lewat `setAicc` dan `aiState` di `MainActivity.kt`.
- AICC nonaktif: tugas agen dari Kopilot ditolak dengan pesan. Mematikan AICC menghentikan agen Web (`AgentControl.stopAll` di Dart) dan agen overlay (`AgentControl.stopAll` di Kotlin).
- Saat sheet dibuka, status dibaca ulang dari native, jadi perubahan dari overlay tetap terlihat.
- Belum dikompilasi dan belum diuji di perangkat.

## Baru: Mode Ketat, pasang APK, hapus foto, detail persetujuan (belum dikompilasi)
- **Mode Ketat** (`AiPrefs.strict`, nyala secara bawaan): setiap aksi AI minta izin, termasuk aksi baca-saja (pindai, cek status, tunggu). Bisa dimatikan dari tombol di panel. Mode Ketat mengalahkan mode otomatis.
  - **Pembacaan layar tidak diberi persetujuan terpisah.** Layar dibaca setiap langkah sebelum AI memutuskan apa pun, jadi persetujuan diminta untuk aksinya, bukan untuk setiap pembacaan.
- **Pasang APK** (`install_apk`, selalu minta izin): menyalin APK dari Unduhan ke cache aplikasi, lalu membuka pemasang sistem lewat `FileProvider`. Pemasangan hanya berjalan setelah Anda menekan Instal di layar sistem.
- **Hapus foto** (`scan_photos` tanpa izin, lalu `delete_photos` selalu minta izin): memindai tangkapan layar lebih dari 30 hari dan gambar WhatsApp lebih dari 90 hari. Penghapusan lewat `MediaStore.createDeleteRequest`, sehingga dialog hapus sistem yang meminta konfirmasi. Batas 100 foto per tugas.
  - **Belum diuji**: membuka dialog dari layanan overlay lewat `startIntentSender` belum pernah diverifikasi di perangkat. Ini bagian yang paling perlu diuji.
  - Nama album dicocokkan dengan `Screenshots` dan `WhatsApp Images`. Nama ini bisa berbeda di beberapa perangkat.
  - Video belum termasuk.
- **Detail di persetujuan**: pindahkan ke tong, hapus foto, dan pasang APK menampilkan nama file (maksimal 5) dan ukuran sebelum disetujui.
- Uninstall tetap lewat `app_info`: AI membuka info aplikasi, dan pengguna yang menekan Copot di dialog sistem.
- Belum dikompilasi dan belum diuji di perangkat.

## Baru: pembersihan file AICC tahap 1 (belum dikompilasi)
- **Pindai** (`scan_cleanup`, tanpa izin): membaca folder Unduhan dan membuat dua kelompok: APK, dan file besar (≥100 MB) yang tidak diubah 90 hari. Hanya membaca. Tong WRT juga ditampilkan.
- **Pindahkan ke tong** (`trash_group`, selalu minta persetujuan): satu kelompok per persetujuan. Batas per tugas 50 file atau 500 MB. Pemindahan = salin, verifikasi ukuran, baru hapus asal. Gagal berarti asal tetap utuh.
- **Pulihkan** (`restore_trash`): mengembalikan file ke lokasi asal. Bila lokasi itu sudah terisi, diberi akhiran angka.
- **Tidak ada penghapusan permanen** di tahap ini. Tong belum punya pembersihan otomatis atau tombol kosongkan.
- Syarat: Android 11 ke atas dan izin "Akses ke semua file" yang diaktifkan pengguna sendiri di pengaturan Android. Izin ini (`MANAGE_EXTERNAL_STORAGE`) biasanya ditolak Play Store, jadi fitur ini hanya cocok untuk APK sendiri.
- Berkas baru: `overlay/Cleanup.kt`. Pemindaian berjalan di thread agen, bukan thread utama.
- **Batas**: "tidak diubah 90 hari" memakai waktu ubah, bukan waktu buka, karena Android tidak mencatat waktu buka untuk aplikasi biasa.
- Belum dikompilasi dan belum diuji di perangkat.

## Baru: ikon AICC bergerak (belum dikompilasi)
- Ikon di tombol AICC (`overlay/AiccIconView.kt`): kepala bot beantena dengan telinga ala robot Android dan gigi di pojok kanan bawah, digambar dengan Canvas tanpa aset.
- Gigi berputar terus saat AICC aktif (2,4 detik per putaran) dan diam saat nonaktif. Animasi dihentikan saat panel ditutup.

## Baru: AICC (Pusat Kendali AI) saklar on/off (belum dikompilasi)
- **Saklar AICC** di panel AI WRT Droid: tombol oranye mengkilap (AKTIF) atau cokelat-oranye redup (NONAKTIF). Mati secara bawaan (`aicc` di `AiPrefs`).
- Saat AICC nonaktif, agen tidak bisa dimulai dari panel dan Mode Kerjakan disembunyikan. Tanya tetap jalan.
- Mematikan AICC langsung menghentikan semua agen yang berjalan (`AgentControl.stopAll`).
- Baris ini sudah tidak berlaku: saklar AICC kini ada di sheet Kopilot (lihat bagian saklar AICC di Kopilot Flutter di atas).
- Belum dikompilasi dan belum diuji di perangkat.

## Baru: deteksi berputar Web lebih andal (belum dikompilasi)
- **Sadar layar**: aksi sama berulang dihentikan hanya bila halaman juga tidak berubah. Gulir daftar panjang yang masih mengubah isi halaman tidak lagi dihentikan keliru (`detectStall` di `services/agent_core.dart`).
- **Pola A-B-A-B**: halaman yang bolak-balik di antara dua keadaan selama tiga putaran dihentikan.
- **Try/catch**: galat `snapshot()` langsung menghentikan agen dengan pesan. Galat `act()` dicatat sebagai langkah gagal; dua galat berturut-turut menghentikan agen.
- **Batas yang masih ada**: halaman yang berubah terus (misalnya jam atau iklan berputar) tidak terdeteksi berputar. Ini ditangani oleh batas langkah maksimum. Versi Droid belum mendapat perbaikan A-B-A-B.
- Tes baru: `test/agent_stall_test.dart`. Belum dijalankan.

## Baru: panel kontrol AI (riwayat, log, Hentikan semua) (belum dikompilasi)
- **⏹ Hentikan semua**: tombol merah di panel AI WRT Droid dan di sheet Kopilot WRT Web. Menghentikan SEMUA agen yang berjalan, termasuk yang sedang menunggu persetujuan. Di Droid juga ada tombol **⏹ Hentikan AI** di notifikasi overlay, sehingga bisa dipakai walau panel tertutup. Di Droid: `AgentControl` (`overlay/AgentControl.kt`); di Web: `AgentControl` (`services/web_agent.dart`).
- **🕘 Riwayat**: 30 tugas terakhir (status, waktu, jumlah langkah). Di Droid ditampilkan di panel; di Web lewat ikon riwayat di sheet Kopilot, ketuk satu tugas untuk melihat log-nya.
- **📜 Log terakhir**: rincian langkah tugas terakhir. Log per tugas dipotong ke 4000 karakter.
- **Status tugas**: selesai, dihentikan, tanya, dilewati, diblokir, gagal, berhenti.
- **Privasi**: riwayat hanya berisi teks tugas, waktu, status, jumlah langkah, dan log langkah. Tidak ada kunci API, isi kolom, atau isi layar mentah. Disimpan di perangkat (`wrt_ai_history` di Droid, `wrt_agent_history_v1` di Web).
- Berkas baru: `overlay/AgentControl.kt`, `lib/services/agent_history.dart`, tes `test/agent_history_test.dart`.
- **Catatan jujur**: belum dikompilasi dan tes belum dijalankan (sandbox tidak punya Flutter/Android SDK). Uji dulu: jalankan tugas panjang lalu tekan "Hentikan semua" saat menunggu persetujuan (agen harus berhenti, bukan lanjut), tekan "Hentikan AI" di notifikasi saat panel tertutup, dan cek riwayat setelah tugas selesai, gagal, dan dihentikan.

## Baru: AI di Play Store dan bar notifikasi/panel cepat (belum dikompilasi)
- **Dibuka dengan persetujuan**: `com.android.vending` (Play Store) dan `com.android.systemui` (bar notifikasi, panel cepat) tidak lagi di `BLOCKED_PKGS`. Pindah ke `GATED_PKGS` di `access/WrtAccessibilityService.kt`.
- **Setiap langkah di sana minta izin**, juga saat mode otomatis menyala (`gated` di `overlay/AiAgent.kt`). Membuka Play Store lewat `open_app` juga minta izin dulu (`isGatedLaunchTarget`).
- **Layar kunci tetap ditolak**: bila `KeyguardManager.isKeyguardLocked()` true (atau tidak bisa dibaca), pembacaan layar mengembalikan `blocked`, jadi AI tidak menyentuh apa pun di layar kunci.
- Prompt agen diberi aturan (14): Play Store dan bar notifikasi boleh dipakai, instal/bayar hanya bila jelas diminta.
- Tetap tertutup seperti sebelumnya: pengaturan Android, pemasang APK, dan izin hanya lewat Mode Pengaturan; kolom kata sandi ditolak.
- **Catatan jujur**: belum dikompilasi dan belum diuji di perangkat. Uji dulu: "buka notifikasi lalu hapus notifikasi X" (harus minta izin tiap langkah), "buka Play Store cari aplikasi X" (harus minta izin saat membuka), dan pastikan saat layar terkunci AI berhenti dengan pesan "Layar terkunci".

## Mode Kerjakan: dua aksi baca-saja baru (belum dikompilasi)
Lanjutan dari perbaikan di atas, sama-sama hanya di **WRT Droid** (`AiAgent.kt`/`WrtAccessibilityService.kt`). Tidak ada izin Android baru dan tidak ada pelonggaran daftar paket terblokir.
- **`device_status`**: baterai (persen + status isi daya), jenis jaringan aktif (Wi-Fi/Data seluler/VPN/Ethernet/tidak ada), volume media + mode dering, dan waktu saat ini. Baca-saja lewat API publik Android (`BatteryManager`, `ConnectivityManager`, `AudioManager`), tidak menyentuh layar atau aplikasi lain.
- **`list_apps`**: mencari nama aplikasi terpasang menurut kata kunci (maks 8 hasil), supaya AI memastikan ejaan nama yang persis sebelum `open_app`/`app_info` alih-alih menebak-nebak.
- **Tanpa persetujuan per langkah** (beda dari aksi lain): keduanya baca-saja dan tidak berefek apa pun, jadi tidak perlu ditanya — **kecuali Mode Pengaturan sedang aktif**, yang tetap meminta persetujuan di SEMUA langkah tanpa kecuali sesuai aturan v1.45.3.
- Kedua aksi ini TIDAK menghitung sebagai "layar tidak berubah" dan tidak memicu deteksi macet, karena memang tidak dimaksudkan mengubah layar.
- File diubah (tambahan dari perbaikan sebelumnya): `access/WrtAccessibilityService.kt` (dua fungsi baru), `overlay/AiAgent.kt` (dua aksi baru + prompt).
- **Catatan jujur**: belum dikompilasi/diuji di perangkat; hanya keseimbangan kurung yang diperiksa secara statis.

## Perbaikan Mode Kerjakan: lebih cepat, akurat, dan lengkap (belum dikompilasi; versi belum dinaikkan)
**Lebih cepat**
- Jeda tetap 1 detik diganti **menunggu layar stabil** (`settle` di `AiAgent.kt`): dua pembacaan berturut-turut sama, biasanya ~0,5 dtk; buka aplikasi/tautan ditunggu sampai aplikasi baru benar-benar tampil (maks 4,5 dtk). Layar hasil `settle` dipakai ulang di langkah berikutnya, jadi tidak ada pembacaan ganda.
- `type` punya `submit:true` (isi + Enter dalam satu langkah, satu panggilan model lebih sedikit). `max_tokens` 400 → 320, `temperature` 0,1, koneksi 10 dtk / baca 60 dtk.
- **Coba ulang otomatis** (3x, jeda 1,5/3 dtk) untuk 429, 5xx, waktu habis, dan jaringan putus; galat 401/402/404 tetap langsung berhenti. Berlaku di agen Droid (Kotlin) dan WRT Web (Dart).

**Lebih akurat**
- Setiap aksi dilaporkan ke model dengan efeknya: **"layar berubah" / "layar TIDAK berubah"** (sidik jari layar). Dua aksi tanpa efek memunculkan peringatan di prompt; tiga berturut-turut menghentikan agen.
- Kolom isian ditandai **(kosong)/(terisi)/(fokus)** tanpa membaca isinya (privasi tetap); area gulir ditandai **bisa naik/turun atau sudah di ujung**; gulir memilih area terbesar dan jujur saat sudah di ujung.
- Pencocokan nama aplikasi: persis > diawali > mengandung > semua kata cocok; seri dipilih nama terpendek.
- Parser JSON: mengabaikan blok `<think>` (mis. DeepSeek R1), peka tanda kutip, memakai objek terakhir yang punya `action`, dan menormalkan nama aksi yang sering keliru (`click`→`tap`, `input`→`type`, dst.). Sama di `agent_core.dart` (WRT Web), dengan tes baru.
- **Pengaman persetujuan**: bila pengguna menunggu >1,5 dtk sebelum menyetujui, elemen yang disetujui dicocokkan ulang (paket + label nomor itu); bila layar sudah berubah, langkah dibatalkan dan layar dibaca ulang, bukan dieksekusi pada elemen yang salah.
- Pemeriksaan "berputar" tidak lagi menghentikan gulir daftar panjang selama layar terus berubah.

**Lebih lengkap**
- Batas langkah 12 → **20** (WRT Droid dan WRT Web).
- Aksi baru di WRT Droid: `long_press`, `swipe_left`/`swipe_right`, `submit`, `open_url` (hanya http/https, **selalu ditanya**), `wait` dengan `seconds` (1–5). `submit` dan `open_url` tidak pernah jalan otomatis.
- `open_settings` menambah halaman `jaringan`, `nfc`, `info_perangkat` (hanya dibuka; tetap tanpa Aksesibilitas, admin perangkat, sumber tak dikenal, izin).
- `done` kini diminta memuat hasil/jawaban lengkap untuk pengguna.

**Sengaja TIDAK diubah**: `BLOCKED_PKGS`/`SETTINGS_PKGS`, penolakan kolom kata sandi, daftar kata sensitif, persetujuan per langkah di Mode Pengaturan dan layar WRT, serta tidak adanya `navigate` bebas di WRT Web. Tidak ada aksi koordinat bebas (agar penjagaan per paket tidak bisa dilewati). Kendali dari perangkat lain tetap belum ada (lihat catatan v1.45.2).
- **Catatan jujur**: ditulis tanpa Kotlin/Flutter di sandbox; hanya keseimbangan kurung yang diperiksa. Jalankan `flutter analyze`, `flutter test`, `flutter build apk`, lalu uji di perangkat: "buka YouTube lalu cari lagu X" (submit + open_app), tugas yang butuh gulir panjang, dan tugas yang sengaja gagal (harus berhenti dengan pesan layar tidak berubah).
- File diubah: `overlay/AiAgent.kt`, `access/WrtAccessibilityService.kt`, `lib/services/agent_core.dart`, `lib/services/web_agent.dart`, `lib/screens/settings_screen.dart` (teks 20 langkah), `test/agent_core_test.dart`.

## Baru di v1.45.3: Mode Pengaturan, semua langkah dengan persetujuan (belum dikompilasi)
- **Pengaturan → Kopilot AI → Mode Pengaturan** (mati secara bawaan; muncul bila Mode Agen menyala; ada dialog peringatan saat dinyalakan). Bila menyala, AI boleh mengoperasikan **pengaturan Android, layar izin, dan pemasang APK**.
- **Setiap langkah wajib disetujui**, tanpa kecuali: `needAsk` selalu true, mode otomatis dimatikan otomatis (saling lepas dengan "Jalankan langkah aman otomatis"). Permintaan di layar pengaturan diberi awalan 🔧 dan nama aplikasi.
- **Tetap tertutup**: Play Store, SystemUI, kolom kata sandi, dan semua yang di luar Mode Agen. Prompt AI diberi aturan tambahan agar tidak mengubah Aksesibilitas, admin perangkat, Play Protect, kunci layar, atau memberi izin di luar TUGAS.
- Mekanisme: `BLOCKED_PKGS` dipecah; `SETTINGS_PKGS` hanya terbuka bila `AiPrefs.agentSettings` true (`isBlockedPkg` di `WrtAccessibilityService.kt`). `open_settings`/`app_info` tidak lagi mengakhiri tugas pada mode ini sehingga AI bisa lanjut mengetuk di layar yang terbuka.
- Batas Android yang tetap berlaku: sebagian dialog izin/pemasang sengaja menolak ketukan dari layanan aksesibilitas, jadi beberapa langkah tetap harus Anda tekan sendiri.
- Belum dikompilasi: uji di perangkat dengan tugas kecil dulu (mis. "matikan bluetooth"), pastikan tiap langkah muncul sebagai permintaan.

## Baru di v1.45.2: AI membukakan pengaturan HP dan info aplikasi (belum dikompilasi)
- Mode Kerjakan di WRT Droid punya dua aksi baru: `open_settings` (wifi, bluetooth, layar, suara, baterai, lokasi, tanggal, bahasa, mode_pesawat, penyimpanan, daftar_aplikasi) dan `app_info` (halaman info aplikasi: paksa berhenti, izin, hapus, penyimpanan).
- **Hanya membuka layarnya.** Layar pengaturan tetap masuk `BLOCKED_PKGS`, jadi AI tidak bisa mengetuk apa pun di sana; pengguna sendiri yang mengubah nilainya. Tugas AI berakhir begitu layar terbuka.
- Dua aksi ini **selalu** meminta izin per langkah, juga saat mode otomatis menyala (`AgentRisk.isRisky`). Aksesibilitas, admin perangkat, sumber tak dikenal, izin, dan info aplikasi WRT sendiri atau aplikasi sistem terblokir sengaja tidak ada di daftar.
- Daftar putih ada di `SETTINGS_PAGES` pada `access/WrtAccessibilityService.kt`; aksi dan prompt di `overlay/AiAgent.kt`. Memperluas daftar ini perlu ditinjau dan dicatat di sini.
- Belum ada: kendali dari perangkat lain (jarak jauh). Itu butuh desain terpisah (pemasangan perangkat, otentikasi, saluran terenkripsi); tidak dibangun tanpa rancangan keamanan.
- Kotlin belum dikompilasi: jalankan `flutter build apk`, lalu uji di perangkat: perintah "buka pengaturan wifi" dan "buka info aplikasi X".

## Baru di v1.45.1: perbaikan dan pelengkap HAR (belum dikompilasi)
- **Rincian entri terstruktur**: ketuk satu permintaan di Pratinjau/Berkas HAR → bagian Ringkasan, Waktu, Parameter query, Header permintaan, Isi permintaan, Header respons, Isi respons, dan Pesan WebSocket (sebelumnya hanya JSON mentah). Tombol salin: **URL**, **cURL** (nilai `[redacted]` perlu diganti sendiri), **Isi respons**, **JSON mentah**.
- **Ringkasan total** di pratinjau: ukuran isi, rentang waktu, dan jumlah permintaan gagal.
- **Perbaikan**: (1) membuka berkas HAR lalu hanya mengetik di kolom cari tidak lagi mengaktifkan "Simpan salinan" (pencarian hanya memengaruhi tampilan, sehingga salinannya identik dengan aslinya); (2) log "Rekaman HAR dibuang (N entri)" kini menghitung rekaman yang belum tersimpan (sebelumnya selalu 0); (3) "Gagal" tidak lagi menghitung sendBeacon (memang tanpa status); (4) penulisan JSON HAR besar dikerjakan di isolate lain (`toHarJsonAsync`) agar layar tidak macet.
- Berkas baru: `lib/services/har_entry_tools.dart`, tes `test/har_entry_tools_test.dart`. Tes Dart belum dijalankan; `node tool/har_js_check.js` tetap lulus 69 pemeriksaan.

## Baru di v1.45.0: fitur HAR dipisah dan diperluas (belum dikompilasi)
- **Saklar HAR**: WRT Web → menu ⋮ → *Fitur HAR (rekam jaringan)*, atau Pengaturan. Mati = tombol HAR disembunyikan dan rekaman baru tidak bisa dimulai. Rekaman yang sedang berjalan atau belum tersimpan diminta konfirmasi dulu sebelum dibuang.
- **Penyimpanan terpisah**: HAR disimpan di folder `har/`, ZIP rekam halaman tetap di `recordings/`. Menu ⋮ → **Berkas HAR** dan **Rekam halaman (ZIP)** adalah dua layar terpisah. `.har` lama di `recordings/` dipindahkan otomatis.
- **Alur simpan**: Hentikan → Pratinjau → **Simpan ke Berkas HAR** (berkas `wrt_har_<domain>_<waktu>.har`) → dialog **Bagikan** bersifat opsional.
- **Lebih luas**: gambar, CSS, JS, font, dan media lewat Resource Timing (ukuran, versi HTTP, waktu, dan status bila tersedia). Isi respons dan permintaan berupa teks (XML, JS, CSS, form, text/plain) ikut disimpan dengan batas ukuran. Aliran yang tidak selesai dibatalkan setelah 10 detik. Batas entri naik dari 500 ke 2000.
- Versi 1.45.0+75. Tes: `node tool/har_js_check.js` (69 pemeriksaan) dan `test/har_v2_test.dart`. Tes Dart belum dijalankan.
- Tampilan: label chip (palet warna, filter, pilihan) kini diatur dari skema warna sehingga selalu terbaca di mode terang dan gelap. Tes baru: `test/chip_contrast_test.dart`.
- Pratinjau: filter "Gagal" hanya mencocokkan fetch/XHR yang gagal; resource dengan status tak diketahui tidak lagi ikut terhitung gagal.

## Alur AI usul kode → setujui → jalankan
## Baru: bagian Analisis (belum dikompilasi)
- **Usulan kode**: baris berisiko disorot dengan alasan per baris (`findRisks` di `services/code_proposal.dart`).
- **Baca APK**: izin diberi warna (merah/kuning), split APK ikut dibaca (`apkPaths` di native), laporan bisa disalin atau disimpan ke berkas.
- **Shell sandbox**: sekarang di chat Kopilot dan agen AICC (lihat bagian "Shell digabung ke Copilot dan AICC"). Layar dan tombol Shell sudah dihapus, begitu juga pengelola berkas sandbox; berkas dikelola lewat perintah (`ls`, `cat`, `rm`).
- **Kopilot**: pratinjau isi halaman sebelum dikirim; kode dalam balasan AI tampil sebagai kartu dengan tombol salin.
- Tes baru: `test/analisis_test.dart`. Jalankan `flutter test` dan build APK sebelum dipakai.


- WRT Web → menu ⋮ → **Usulan kode AI**.
- Fitur → **Baca APK**. Shell sandbox: ketik `/sh` di chat Kopilot.
- Pilih OpenAI GPT, Groq, Google Gemini, atau Cloudflare Worker di Pengaturan → Kopilot AI, lalu masukkan key provider dan model. Tidak ada key bawaan atau key build-time.


## Baru di v1.44.0: pilihan IP selain input manual
**Setting profil → IP perangkat** (`widgets/ip_picker_sheet.dart`, `services/ip_options.dart` baru):
- Tombol baru **"Pilih IP (IP keluar, proxy, riwayat)"** di bawah kolom IP (ikon daftar di kolom juga membuka lembar yang sama). Input manual tetap ada.
- **IP keluar sekarang**: ukur IP yang dilihat aplikasi saat ini (lewat VPN/proxy sistem bila aktif). Pasti lolos kunci IP.
- **Dari proxy**: IP keluar hasil tes di Manajer Proxy (dengan negara, urut dari terdekat ke lokasi aktif). Proxy yang belum dites menampilkan IP servernya dengan tanda "belum dites".
- **Terakhir dipakai**: 6 IP terakhir yang pernah disimpan di profil (bisa dihapus satu per satu).
- Bila memilih IP milik proxy yang belum dipakai, muncul tawaran **"Pakai"** untuk sekalian memilih proxy itu, karena kunci IP hanya lolos bila jalurnya sama.
- Tes baru: `test/ip_options_test.dart`. Versi 1.44.0+74. Belum dikompilasi dan tes belum dijalankan.

## Baru di v1.43.0: ikon profil beranimasi + identitas custom wajib
**Tampilan profil** (`widgets/profile_avatar.dart` baru, `widgets/profile_summary.dart` ditulis ulang):
- **Ikon profil beranimasi**: inisial nama HP di cakram gradien, cincin gradien yang terus berputar, satelit kecil mengorbit, halo berdenyut saat profil aktif, dan titik status (hijau = aktif, oranye = belum lengkap) dengan riak. Muncul dengan efek pantul. Semua gerak berhenti bila "Hapus animasi" menyala.
- **Kartu identitas baru** di WRT Web dan WRT Droid: latar gradien, label status "Identitas custom aktif"/"Wajib dilengkapi", dan 4 petak (IP custom, Lokasi custom + koordinat, Software, Jaringan) yang muncul berurutan.

**Lokasi & IP custom wajib** (gagal tertutup):
- **WRT Web** (`screens/web_mode_screen.dart`): situs tidak dibuka bila profil custom belum lengkap atau koordinat lokasinya belum ditemukan; muncul dialog dengan tombol "Buka Setting profil".
- **Kunci IP** (`screens/webview_screen.dart`): pemeriksaan IP custom tetap berjalan walau Penjaga IP dimatikan. IP keluar beda dari IP custom → halaman diblokir.
- **WRT Droid** (`screens/droid_mode_screen.dart`): penerapan profil kini selalu dijalankan (tidak lagi bergantung saklar "Terapkan otomatis"). Tombol "Buka tetap" dihapus: bila lokasi tiruan belum aktif atau IP belum sama, aplikasi tidak dibuka. Saklar di Setting profil diganti keterangan "Wajib".
- **Panel status mengambang** (`services/session_status.dart`): menampilkan "Lokasi custom" dan "IP custom" dari Setting profil di kedua mode.
- **Catatan jujur**: IP yang dilihat situs/aplikasi hanya bisa berubah lewat proxy/VPN yang IP keluarnya sama dengan IP custom; WRT tidak bisa mengarang IP. Tanpa itu, situs/aplikasi kini akan diblokir. IP lokal (mis. 192.168.x.x) tidak bisa dikunci.
- Tes baru: `test/profile_avatar_test.dart`. Versi 1.43.0+73. Belum dikompilasi dan tes belum dijalankan; golden layar utama perlu `--update-goldens`.

## Baru di v1.42.2: perbaikan lanjutan bagian profil
**Setting profil (profil perangkat)** (`screens/device_profile_screen.dart`, `models/device_profile.dart`):
- **Tombol Simpan bisa macet selamanya**: bila pencarian lokasi atau penyimpanan gagal/lambat, status "menyimpan" tidak pernah dilepas dan form terkunci. Kini pencarian koordinat dibatasi 20 detik, galat ditangkap dan tampil sebagai pesan, dan form kembali bisa dipakai.
- **Penerapan gagal tanpa kabar**: galat saat "Terapkan" setelah simpan dulu tidak tertangkap; kini ada pesan "Profil tersimpan, tetapi belum bisa diterapkan". Galat badge overlay tidak lagi membatalkan simpan.
- **Satu kolom bertipe salah menghapus seluruh profil perangkat** saat dimuat; kini dibaca toleran. Koordinat di luar jangkauan (lintang > 90, bujur > 180) atau hanya sebelah dibuang, jadi lokasi tiruan tidak memakai titik palsu.

**Daftar profil** (`screens/settings_screen.dart`, `services/profile_service.dart`):
- **Ketuk ganda "Tambah profil"** membuat dua profil; kini dikunci selama proses.
- **Nama ganda "Profil Baru"**: kini otomatis "Profil Baru 2", "Profil Baru 3", dst.
- **Label "proxy" tidak muncul** untuk profil yang memakai proxy dari Manajer Proxy (hanya yang memakai kolom teks); kini keduanya.
- **Simpan profil yang sudah dihapus** diam-diam tidak menyimpan namun layar bilang "Profil disimpan"; kini muncul pesan galat.
- Tes ditambah di `test/profile_robust_test.dart`. Versi 1.42.2+72.
- **Catatan jujur**: belum dikompilasi dan tes belum dijalankan. Belum saya telusuri: penerapan profil ke WebView (`fingerprint_script.dart`) dan penerapan otomatis saat membuka situs. Beri tahu gejalanya bila bug ada di sana.

## Baru di v1.42.1: perbaikan bug isi profil
**Layar Edit profil** (`screens/profile_edit_screen.dart`):
- **Simpan ganda**: menekan "Simpan" (atas) lalu "Simpan profil" (bawah) bisa menyimpan dua kali dan menutup dua layar. Kini dikunci selama menyimpan, tombol menampilkan indikator, dan galat penyimpanan tampil sebagai pesan.
- **Nilai diam-diam diganti**: angka kosong/salah dulu jadi 412/915/8/8/1 tanpa pemberitahuan, dan angka di luar batas dipotong diam-diam. Kini setiap kolom (lebar 240–8192, tinggi 320–16384, core 1–64, memori 1–128, seed 0–2147483647) diperiksa dan menampilkan galat merah di tempatnya; kolom hanya menerima angka.
- **Zona waktu sembarang** kini ditolak dengan pesan (contoh: Asia/Jakarta), bukan masuk ke skrip penyamaran.
- **Bahasa tidak ikut berubah** saat zona waktu diubah/diisi dari lokasi: kini diperbarui seketika.
- **Perubahan hilang saat kembali**: kini ada konfirmasi "Buang perubahan?" bila ada yang belum disimpan.
- Batas panjang tiap kolom (nama 40, model 40, UA 512, platform 64, proxy 256) ditampilkan lewat pembatas ketik, bukan dipotong saat simpan. Keyboard menutup saat daftar digulir.

**Data & impor** (`models/identity_profile.dart`, `services/profile_service.dart`, `providers/app_state.dart`):
- `fromJson` dulu **melempar galat** untuk angka berbentuk 412.0 atau teks "412" (umum di JSON hasil sunting manual); kini toleran dan tipe salah memakai nilai bawaan.
- **Satu entri profil rusak membuat seluruh daftar tidak terbaca**; kini entri rusak dilewati dan id ganda dibuang.
- **Impor profil tanpa id menimpa profil "default"**; kini diberi id baru. Satu entri rusak tidak lagi membatalkan seluruh impor.
- `sanitized()` kini juga memeriksa bentuk zona waktu dan bahasa, serta membatasi canvas seed.
- Tes baru: `test/profile_robust_test.dart`. Versi 1.42.1+71.
- **Catatan jujur**: belum dikompilasi dan tes belum dijalankan. Bagian lain profil (Profil perangkat/`device_profile_screen.dart`, penerapan profil ke WebView) belum saya periksa, jadi bila bug yang Anda lihat ada di sana, sebutkan gejalanya.

## Baru di v1.42.0: persetujuan lebih lengkap
- **Empat bagian baru** (bisa dilipat, juga ikut di Salin/Bagikan): **Data di ponsel Anda** (apa yang disimpan dan bagaimana disamarkan), **Koneksi ke layanan luar** (situs yang dibuka, tes IP Cloudflare/ipify, OpenStreetMap, GitHub, provider AI yang dipilih), **Kendali Anda** (matikan AI, cabut izin, hapus data, baca ulang persetujuan), **Tanggung jawab & jaminan** (pakai hanya pada milik sendiri/izin, jawaban AI bisa keliru, tanpa jaminan).
- Isi disusun dari kode: izin di `AndroidManifest.xml`, alamat yang benar-benar dihubungi, penyimpanan terenkripsi untuk kunci API, riwayat sesi yang disamarkan.
- **Persetujuan dinaikkan ke versi 2** (`kConsentVersion = 2`, kunci `wrt_consent_v2`) karena ada pengungkapan baru: **semua pengguna, termasuk yang lama, diminta menyetujui ulang sekali** (dan melihat pra-muat 15 detik sekali lagi). Bila tidak diinginkan, kembalikan keduanya ke 1.
- Diubah: `screens/consent_screen.dart`, `services/prefs_keys.dart`, `test/consent_flow_test.dart`, `pubspec.yaml` (1.42.0+70).
- **Catatan jujur**: belum dikompilasi dan tes belum dijalankan. Mohon periksa ulang setiap butir terhadap perilaku app sebenarnya (terutama lokasi penyimpanan rekaman halaman dan kapan pemeriksaan pembaruan berjalan) dan, bila ada kewajiban hukum untuk pengguna di negara Anda, minta tinjauan hukum; teks ini bukan nasihat hukum.

## Baru di v1.41.1: butir "Android ID / IMEI" dihapus dari persetujuan
- Baris "Identitas perangkat (Android ID / IMEI) tidak diubah." dihapus dari bagian **Batas aplikasi**. Tiga butir lain tetap.
- Diubah: `screens/consent_screen.dart`, `pubspec.yaml` (1.41.1+69). Versi persetujuan tidak dinaikkan.

## Baru di v1.41.0: teks persetujuan dirapikan
- **Data & AI**: nama fitur "White Rabbit Neo (Kopilot AI)" tampil di depan; provider AI yang dipilih tetap disebut sebagai penyedia model tujuan data, dan kunci API ditulis "bawaan atau yang Anda atur di Pengaturan" (app memang punya kunci bawaan).
- **Batas aplikasi**: kalimat dibuat lebih positif ("Perlindungan berlapis: proxy, DNS, VPN lokal, dan lokasi tiruan aktif sesuai pilihan"), tetapi tetap jujur: cakupan sesi WRT vs seluruh ponsel (VPN lokal) dan "Android ID / IMEI tidak diubah" tetap tertulis.
- `kConsentVersion` dan kunci `wrt_consent_v1` **tidak dinaikkan** (isi fakta sama, hanya redaksi), jadi pengguna lama tidak diminta setuju ulang. Naikkan keduanya bila nanti ada perubahan makna.
- Diubah: `screens/consent_screen.dart`, `pubspec.yaml` (1.41.0+68).

## Baru di v1.40.0: kualitas grafik ala iOS (menu tetap sama)
- **Tidak ada menu atau fitur yang diubah.** Hanya tampilan dan rasa: tema, ikon, gambar, gulir.
- **Sudut squircle** (`squircle()` di `app_theme.dart`): kartu, dialog, dan lembar bawah memakai sudut "continuous" ala iOS yang menyambung halus ke sisi lurus (bukan busur lingkaran biasa).
- **Tombol utama**: tepi kaca (garis terang tipis) di sekeliling tombol terisi, melengkapi cahaya bayangan yang sudah ada. Sentuhan memakai sorotan dan riak berwarna tema yang lebih lembut.
- **Ikon gradien**: `proGradient` kini 3 titik warna (sorotan terang → warna utama → tersier) dan ikon aktif punya cahaya lembut, jadi tampak berkilap dan berkedalaman, bukan rata.
- **Gambar lebih tajam**: semua `Image.asset` dan `Image.memory` memakai `FilterQuality.high`; logo `assets/wrt_logo.png` diperbesar 3x (428 → 1284 px) dengan Lanczos + penajaman tipis supaya tidak buram di layar kerapatan tinggi. **Jujur**: ini memperhalus, bukan menambah detail; untuk 1000 px sungguhan butuh file logo sumber (SVG atau PNG besar).
- **Gulir ala iOS**: fisika memantul di ujung daftar dan tanpa kilau biru overscroll Android (`_SmoothScrollBehavior` di `main.dart`).
- **Gamut warna luas**: `android:colorMode="wideColorGamut"` di `AndroidManifest.xml`, memakai warna P3 yang lebih kaya pada layar yang mendukung. **Jujur**: dampaknya bergantung pada versi Flutter/Impeller dan layar; di perangkat lain tidak berefek. Bukan HDR sungguhan.
- **Palet warna tidak diubah** (dijaga tes kontras 4,5:1 di `theme_palette_test.dart`).
- File diubah: `theme/app_theme.dart`, `widgets/pro_icons.dart`, `main.dart`, `AndroidManifest.xml`, `assets/wrt_logo.png`, 7 file pemakai gambar, `test/gfx_quality_test.dart` (baru), `pubspec.yaml` (1.40.0+67).
- **Catatan jujur**: belum dikompilasi dan tes belum dijalankan (tanpa Flutter di sandbox). Jalankan `flutter analyze` dan `flutter test`. Cek di ponsel: sudut kartu terlihat seukuran sebelumnya (kalau terlalu bulat/kotak, ubah `_squircleScale`), gulir memantul tidak mengganggu tarik-untuk-muat-ulang di WRT Droid, dan tepi kaca tombol tidak terlalu terang di tema terang.

## Baru di v1.39.0: animasi lebih penuh di seluruh alur awal
- **Efek baru** (`widgets/fx.dart`): `AuroraBackdrop` (bola cahaya lembut melayang), `ShineSweep` (kilau diagonal sesekali di atas logo/tombol), `Breathing` (napas pelan), plus penggambar riak radar dan satelit orbit.
- **Splash**: latar aurora memudar masuk, cahaya berdenyut di belakang logo, kilau melintas di logo, riak radar + tiga satelit berekor mengorbit cincin, bilah progres berpendar.
- **Pra-muat engine 15 detik**: latar aurora mengikuti warna tema, cahaya inti menguat seiring progres, riak radar dan satelit orbit, kilau di logo, bilah progres berpendar, baris log masuk dari kiri satu per satu.
- **Layar persetujuan**: tiga butir pertama muncul bertahap, ikon peringatan "bernapas", tombol "Setuju dan lanjutkan" berpendar dan berkilau saat sudah aktif.
- **Indikator langkah**: garis penghubung terisi dengan animasi, lingkaran selesai berubah warna halus, langkah aktif punya halo berdenyut.
- **Transisi layar**: pindah splash → persetujuan → pra-muat → utama memakai fade + zoom halus (400 ms); transisi halaman (push) menambah zoom 0,97 → 1 dan halaman lama mundur sedikit.
- Semua patuh "Hapus animasi" (diam total / tanpa pembungkus), berhenti bersama widgetnya, dan digambar di layer sendiri (`RepaintBoundary`).
- File baru: `widgets/fx.dart`, `test/fx_test.dart`. Diubah: `splash_screen.dart`, `engine_preload_screen.dart`, `consent_screen.dart`, `flow_steps.dart`, `main.dart`, `motion.dart`, `test/consent_flow_test.dart` (animasi dimatikan di tes supaya `pumpAndSettle` tidak menunggu animasi berulang), `pubspec.yaml` (1.39.0+66).
- **Catatan jujur**: belum dikompilasi dan tes belum dijalankan (tanpa Flutter di sandbox). Jalankan `flutter analyze` dan `flutter test`. Cek di ponsel: tidak patah-patah di HP lemah (kalau patah, kecilkan `intensity` atau hapus `AuroraBackdrop` di splash/pra-muat), logo masih mendarat tepat di banner saat terbang (zoom 0,985 di layar utama sempat ditambah), dan bayangan tombol persetujuan sejajar dengan sudut tombol.

## Baru di v1.38.0: layar persetujuan lebih profesional
- **Bagian bisa dilipat**: "Izin wajib" (terbuka), "Izin opsional & atas izin Anda", "Data & AI", "Batas aplikasi", masing-masing berjudul dengan jumlah butir.
- **Lencana per izin**: Wajib, Opsional, Atas izin Anda.
- **Kotak WARNING dirapikan**: ikon perisai, judul, satu kalimat inti (AI), imbauan penggunaan dengan tulisan lebih kecil; warna merah diredam.
- **Indikator langkah** (`widgets/flow_steps.dart`): Persetujuan, Pra-muat, Siap; juga tampil di layar pra-muat.
- **Penguncian gulir**: kotak centang dan tombol baru aktif setelah teks digulir sampai bawah (petunjuk "Gulir sampai bawah untuk melanjutkan"). Bila isi muat di layar tanpa gulir, langsung aktif.
- **Versi dan bagikan**: "Versi persetujuan 1 · tanggal", tombol Salin dan Bagikan teks lengkap (`consentPlainText()`), serta menu **Pengaturan → Privasi & tentang → Persetujuan & izin** untuk membaca ulang (mode baca, tanpa centang).
- **Tipografi dan tombol**: lebar teks dibatasi 640 dp (tablet), jarak seragam; tombol utama penuh setinggi 52, "Tidak setuju, keluar" teks kecil abu-abu dengan jarak dari tombol utama; getaran halus saat centang dan saat setuju.
- File baru: `widgets/flow_steps.dart`. Diubah: `consent_screen.dart`, `engine_preload_screen.dart`, `settings_screen.dart`, `test/consent_flow_test.dart`.
- **Catatan jujur**: belum dikompilasi dan tes belum dijalankan (tanpa Flutter di sandbox). Cek di ponsel: penguncian gulir terasa wajar, teks tidak terpotong di layar kecil/font besar, dan Bagikan membuka lembar bagikan Android.

## Baru di v1.37.0: persetujuan pengguna dan pra-muat engine 15 detik
- **Alur baru**: animasi awal (splash) → **persetujuan** → **pra-muat engine 15 detik** → (panduan singkat, bila belum pernah) → layar utama.
- **Layar persetujuan** (`screens/consent_screen.dart`): kotak **WARNING** berisi kalimat AI (`kConsentAiLine`) dan imbauan agar tidak dipakai untuk meniru, menipu, atau hal yang tidak diinginkan; penjelasan setiap izin yang diminta (sesuai `AndroidManifest.xml`) beserta alasannya; penjelasan data dan AI (dikirim ke provider AI yang dipilih bila Kopilot dinyalakan); batas aplikasi. **Dua kotak centang** (sudah membaca; akan memakai dengan bijak) harus dicentang keduanya agar tombol "Setuju dan lanjutkan" aktif. "Tidak setuju, keluar" menutup app. Persetujuan disimpan di `wrt_consent_v1` (naikkan angkanya bila teks berubah agar diminta ulang).
- **Pra-muat engine** (`screens/engine_preload_screen.dart`): 15 detik dengan cincin berputar, bilah progres, dan log. Pemeriksaan sungguhan (profil, jaringan, modul lokasi, overlay, daftar aplikasi) berjalan di dalamnya dan hasilnya ditulis "OK" atau "dilewati". Durasi 15 detik tetap, jadi sebagian besar adalah jeda tampilan, bukan waktu kerja. Hanya tampil **sekali**, tepat setelah menyetujui; peluncuran berikutnya hanya splash.
- Splash sebelum persetujuan menulis "Menunggu persetujuan" (bukan "Engine siap"). Pengguna lama (yang sudah memakai versi sebelumnya) akan melihat persetujuan dan pra-muat satu kali.
- **Kalimat AI**: layar persetujuan menulis "AI Kopilot (White Rabbit Neo 11.0.01 Extreme)" sebagai nama fitur, bukan klaim mesin dasar: Kopilot tetap memakai model dari provider pilihan di Pengaturan. Ubah di `kConsentAiLine` (`consent_screen.dart`).
- File baru: `consent_screen.dart`, `engine_preload_screen.dart`, `test/consent_flow_test.dart`. Diubah: `main.dart`, `splash_screen.dart` (`readyLabel`), `prefs_keys.dart`.
- **Catatan jujur**: belum dikompilasi dan tes belum dijalankan (tanpa Flutter di sandbox). Jalankan `flutter analyze` dan `flutter test`; di ponsel cek teks persetujuan tidak terpotong di font besar dan layar kecil.

## Baru di v1.36.0: gerak mikro di saklar dan daftar aplikasi Droid
- **Saklar berpegas** (`SpringSwitch`, `SpringSwitchListTile` di `widgets/spring_switch.dart`): kenop meluncur dengan fisika pegas (sedikit melewati ujung lalu kembali), melebar saat ditekan, getaran halus tiap ganti. Semua `SwitchListTile` dan `Switch` di app diganti ke widget ini (Pengaturan, Lokasi, Profil, Proxy, Jaringan, dll.).
- **Shimmer saat daftar aplikasi dimuat** (`widgets/shimmer.dart`): kerangka grid 3 kolom berbentuk kartu aplikasi dengan sapuan kilau menggantikan lingkaran putar di WRT Droid, lalu daftar asli memudar masuk. Satu controller untuk seluruh grid; tetap bisa ditarik untuk muat ulang.
- **Boot mini saat ikon aplikasi diketuk** (`widgets/launch_boot.dart`): ikon aplikasi muncul dengan cincin berputar dan tiga baris log mengetik (getaran halus tiap baris, total sekitar 0,7 detik), lalu aplikasi dibuka dan overlay memudar. Overlay selalu dicabut walau terjadi galat.
- Sudah ada sebelumnya dan tidak diubah: tombol tahan-untuk-aktifkan dengan cincin progres dan getaran (`HoldToActivateButton`), kartu muncul bertahap (`Reveal`).
- Dengan "Hapus animasi": saklar pindah langsung, shimmer diam (tanpa kilau), boot mini tidak tampil dan tidak ada jeda sebelum aplikasi dibuka. Animasi berhenti saat tab tidak terlihat (TickerMode) dan dibungkus `RepaintBoundary`.
- File baru: `widgets/spring_switch.dart`, `widgets/shimmer.dart`, `widgets/launch_boot.dart`, `test/spring_switch_test.dart`, `test/shimmer_test.dart`, `test/launch_boot_test.dart`. Diubah: `droid_mode_screen.dart`, serta 10 file yang memakai saklar (update, location, profile_edit, session_history, proxy_manager, network_setup, settings, device_profile, webview, page_edit_sheet), `pubspec.yaml` (1.36.0+62).
- **Catatan jujur**: belum dikompilasi dan tes belum dijalankan (tanpa Flutter di sandbox). Jalankan `flutter analyze` dan `flutter test`. Cek di ponsel: saklar tidak terpotong dan tetap mudah diketuk, kerangka shimmer sejajar dengan grid asli, boot mini tidak terasa memperlambat pembukaan aplikasi (kalau iya, kurangi `_lineMs` di `launch_boot.dart`), dan getarannya halus. Saklar di tema terang: cek kontras kenop saat mati.

## Baru di v1.35.0: transisi halaman WRT Web ↔ WRT Droid
- **Sumbu bersama**: halaman baru geser masuk sambil memudar, halaman lama geser keluar ke arah berlawanan (8% lebar, 340 ms), dengan **sapuan blur kaca** sekilas di tengah (`AnimatedIndexedStack`, `widgets/tab_transition.dart`). Arah mengikuti urutan tab.
- **State tetap hidup** seperti IndexedStack: kedua halaman tidak dibangun ulang. Halaman yang tidak terlihat tidak digambar, tidak menerima sentuhan, dan tickernya berhenti (`TickerMode`), jadi animasi di tab lain tidak jalan diam-diam. Ini juga membuat tujuan logo terbang dan polling Droid hanya aktif di tab yang terlihat.
- Dengan "Hapus animasi": pindah langsung tanpa transisi.
- File baru: `widgets/tab_transition.dart`, `test/tab_transition_test.dart`. Diubah: `home_screen.dart`.
- **Catatan jujur**: belum dikompilasi dan tes belum dijalankan (tanpa Flutter di sandbox). Cek di ponsel: blur tidak membuat perpindahan patah-patah di HP lemah (kalau patah, set `blur: 0` di `home_screen.dart`), dan input URL di tab Web tetap terisi setelah bolak-balik.

## Baru di v1.34.0: balasan Kopilot muncul per kata
- **Kata memudar masuk**: selama balasan AI mengalir, tiap kata baru muncul dengan fade ~0,3 detik (`FadeInText`). Riwayat obrolan dan pesan pengguna tampil langsung. Teks tetap bisa dipilih dan disalin.
- **Indikator mengetik**: tiga titik naik-turun bergantian (`TypingDots`) menggantikan lingkaran putar saat menunggu kata pertama.
- **Panel membesar lebih mulus**: animasi tinggi panel 240 ms dengan kurva easeOutCubic (sebelumnya 160 ms).
- Tanpa "Hapus animasi": semua tampil biasa. Ticker fade berhenti sendiri setelah kata terakhir selesai, jadi tidak ada animasi yang berjalan terus.
- File baru: `widgets/streaming_text.dart`, `test/streaming_text_test.dart`. Diubah: `copilot_sheet.dart`.
- **Catatan jujur**: belum dikompilasi dan tes belum dijalankan (tanpa Flutter di sandbox). Cek di ponsel: balasan panjang tidak patah-patah, seleksi teks masih bisa dilakukan setelah balasan selesai, dan tidak ada kedipan di akhir.

## Baru di v1.33.0: splash bersambung ke layar utama
- **Logo terbang**: saat boot selesai, logo splash mengecil dan meluncur ke ikon di banner layar utama (WRT Web). Ikon banner tersembunyi selama penerbangan lalu muncul saat logo mendarat (`widgets/logo_flight.dart`). Bukan Hero karena splash dan layar utama bukan dua rute; tujuan dicari lewat `LogoFlightTarget`, dan hanya tab yang terlihat yang mendaftar.
- **Getaran halus** tiap langkah log boot (`selectionClick`) dan satu getaran ringan saat "Engine siap".
- Tanpa tujuan (mis. onboarding belum selesai) tidak terbang; splash memudar seperti sebelumnya. Dengan "Hapus animasi", logo tidak terbang dan splash tetap memudar biasa.
- File baru: `widgets/logo_flight.dart`, `test/logo_flight_test.dart`. Diubah: `splash_screen.dart` (`onLogoHandoff`), `main.dart`, `particle_network.dart`, `wire_globe.dart`.
- **Catatan jujur**: belum dikompilasi dan tes belum dijalankan (tanpa Flutter di sandbox). Cek di ponsel: logo mendarat tepat di ikon banner, tanpa kedipan di awal, dan getarannya terasa halus.

## Baru di v1.32.0: globe garis di banner WRT Web
- **Globe wireframe** menggantikan rantai partikel di banner WRT Web: garis lintang/bujur berputar, busur cahaya meluncur antar kota (Jakarta, Singapura, Tokyo, London, New York, Sydney, Dubai).
- **Menghadap lokasi profil**: bila Setting profil punya lokasi (atau ada lokasi aktif), globe berputar pelan menghadap titik itu, busur dari beberapa kota menyala ke sana, dan titiknya berdenyut.
- Warna tetap mengikuti hasil Penjaga IP (hijau/oranye/merah); busur lebih cepat saat hijau.
- Patuh pada "Hapus animasi", berhenti saat app di latar belakang, dibungkus `RepaintBoundary`. `ParticleBanner` lama tetap ada di kode.
- File baru: `widgets/wire_globe.dart`, `test/wire_globe_test.dart`. Diubah: `web_mode_screen.dart`.
- **Catatan jujur**: belum dikompilasi dan tes belum dijalankan (tanpa Flutter di sandbox). Cek di ponsel: globe tidak menabrak teks di layar sempit dan font besar.

## Baru di v1.31.0: animasi mengikuti status nyata aplikasi
- **Roda gigi WRT Droid**: berputar pelan saat siaga, **cepat** saat overlay status atau lokasi tiruan hidup (dibaca dari native tiap 5 detik, hanya saat tab Droid terlihat dan app di depan), dan **tersendat merah** saat ada galat (pesan galat tampil menggantikan log boot). Laju dihaluskan, jadi tidak melompat saat status berganti.
- **Partikel WRT Web**: warna mengikuti hasil **Penjaga IP** sesi terakhir: hijau = aman (paket data mengalir di sepanjang garis), oranye = peringatan, merah = diblokir/bocor, warna tema = belum pernah diperiksa. Dicatat lewat `AppState.reportGuardLevel` dari `webview_screen.dart`.
- **Orb AI**: sudah punya keadaan siaga (bernapas), berpikir (berdenyut cepat), dan selesai (berkilau) lewat `copilotIconActivity`; tidak diubah.
- Tetap hormati "Hapus animasi" (diam total), berhenti saat app di latar belakang atau tab tidak terlihat, dan gambar dibungkus `RepaintBoundary`.
- File baru: `widgets/mood.dart`, `test/mood_test.dart`. Diubah: `gear_boot.dart`, `particle_network.dart`, `droid_mode_screen.dart`, `web_mode_screen.dart`, `webview_screen.dart`, `app_state.dart`.
- **Catatan jujur**: ditulis tanpa Flutter di sandbox, jadi belum dikompilasi dan tesnya belum dijalankan. Jalankan `flutter analyze` dan `flutter test`, lalu lihat di ponsel: roda gigi mempercepat saat overlay dinyalakan, dan partikel berubah warna setelah membuka satu situs.

## Baru (belum diberi nomor versi): tombol melayang dirapikan (W Engine, tombol AI, tanpa tombol lokasi)
- **Badge "W ENGINE"** menggantikan tombol logo WRT di overlay. Kapsul kecil dengan bingkai oranye-cyan berputar, **tetap di tengah atas layar** (tepat di bawah status bar, tidak bisa digeser). Isinya: batang sinyal 4 tingkat (cyan = kuat, kuning = sedang, merah = lemah, abu-abu = offline), **nama perangkat kustom** dari *Setting profil*, jenis jaringan + **dBm**, dan **kecepatan unduh**. Dibaca ulang **tiap detik**. Ketuk badge = rincian status (seperti panel lama).
- **Nama perangkat**: diambil dari *Setting profil → Nama perangkat*. Belum diisi atau tidak valid = memakai nama model ponsel. Berubah otomatis saat profil disimpan (`setOverlayDevice`).
- **Sumber sinyal**: Wi-Fi dari `WifiManager` (izin baru `ACCESS_WIFI_STATE`, izin biasa), seluler dari `NetworkCapabilities.signalStrength` (Android 10+; di bawah itu hanya jenis jaringan, batang abu-abu). Saat VPN aktif, yang dibaca jaringan fisik di bawahnya. Kecepatan dari `TrafficStats` seluruh perangkat (dibagi dua saat VPN aktif karena byte terhitung di antarmuka tun dan fisik); angkanya perkiraan.
- **Tombol AI melayang tanpa on/off**: tombol daya dihapus dari dock, dari panel obrolan AI, dan dari orb AI di dalam app (termasuk tahan-orb untuk on/off). On/off AI **hanya** lewat Pengaturan → Kopilot AI → *Tombol "Tanya AI"*. AI dimatikan di sana = tombol AI melayang, orb di app, dan panel obrolan yang terbuka ikut hilang sendiri.
- **Tombol lokasi melayang dihapus**. Lokasi tiruan dinyalakan/dimatikan dari Pengaturan → Lokasi tiruan (layar Lokasi), tidak berubah.
- **Hilang**: tekan-tahan pada badge untuk menutup overlay. Menutup lewat tombol *Tutup* di notifikasi atau saklar di Pengaturan.
- Diubah: `OverlayService.kt`, `AiPanel.kt`, `DockIconView.kt` (jenis ikon POWER dan GPS dibuang), `MainActivity.kt`, `AndroidManifest.xml`, `native_bridge.dart`, `app_state.dart`, `pro_icons.dart` (`AiOrbFab`), `home_screen.dart`, `webview_screen.dart`, `settings_screen.dart`, `test/pro_icons_test.dart`. File baru: `WEngineView.kt`, `SignalSampler.kt`.
- **Catatan jujur**: ditulis tanpa Flutter/Kotlin di sandbox, jadi belum dikompilasi dan belum dilihat di perangkat. Jalankan `flutter analyze`, `flutter test`, `flutter build apk`, lalu cek di ponsel: posisi badge di bawah status bar/lubang kamera, kekuatan sinyal Wi-Fi dan seluler berubah saat berpindah tempat, nama perangkat ikut berganti, dan tombol AI hilang saat AI dimatikan. Bagian lama README di bawah yang menyebut tombol daya AI dan tombol GPS melayang sudah tidak berlaku.

## Baru (belum diberi nomor versi): tema oranye, hitam, putih, cyan, dan kaca
- **Palet**: oranye cerah sebagai warna utama, cyan sebagai aksen, hitam (tema gelap) dan putih hangat (tema terang) sebagai permukaan. Teks di atas oranye dan cyan memakai hampir-hitam agar kontras >= 4,5:1 (diperiksa di `test/theme_palette_test.dart`).
- **Kaca**: kartu, dialog, lembar bawah, dan bilah navigasi tembus pandang dengan garis tepi tipis; kolom isian berlatar kaca lembut. Latar layar sengaja tetap buram agar perpindahan halaman tidak menampakkan halaman lama.
- **Widget baru** `lib/widgets/glass.dart`: `GlassCard` (buram sungguhan dengan BackdropFilter) dan `GlassBackdrop` (latar berpendar oranye dan cyan). Belum dipasang di layar mana pun; pakai di layar yang punya isi bergerak di belakangnya (peta, WebView).
- **Catatan**: panel AI melayang (Kotlin) punya warna sendiri dan belum ikut berubah. Golden test beranda perlu dibuat ulang: `flutter test --update-goldens`.
- Diubah: `lib/theme/app_theme.dart`, `lib/main.dart`, tiga file test (seed warna).

## Baru (belum diberi nomor versi): Setting profil jadi satu menu
- **Satu pintu**: *Setting profil* kini memuat nama perangkat HP (dengan katalog HP), IP perangkat, lokasi, email, dan kartu *Profil identitas*. Kartu itu membuka daftar profil untuk **tambah, edit, hapus, dan pilih aktif**. Tombol *Kelola profil identitas* yang dobel di Pengaturan dihapus.
- **IP perangkat**: ketik manual, atau ketuk ikon daftar untuk memilih dari **katalog IP** (Manajer Proxy yang diberi lokasi), urut dari yang terdekat ke lokasi aktif. Memakai IP keluar hasil tes proxy; bila belum dites, dan alamat proxy bukan IP, diminta tes dulu.
- **Lokasi perangkat**: ikon peta membuka layar Lokasi lengkap (peta, pencarian Nominatim, lokasi detail). Setelah kembali, koordinat terisi di kolom. Di bawah kolom tampil **nama lokasi lengkap (Indonesia)**, **zona waktu**, serta **tanggal dan jam setempat** yang berjalan; juga tampil di ringkasan profil.
- **Edit profil**: tombol *Isi zona waktu dari lokasi aktif*.
- File baru: `lib/widgets/profile_location_preview.dart`, `test/profile_location_preview_test.dart`. Diubah: `device_profile_screen.dart`, `settings_screen.dart`, `profile_edit_screen.dart`.
- **Catatan jujur**: belum dikompilasi dan belum diuji di perangkat. Nama lokasi dan zona waktu butuh internet.

## Baru (belum diberi nomor versi): katalog IP berdasarkan lokasi
- **Katalog IP = Manajer Proxy yang diberi lokasi.** Tidak ada daftar terpisah. Di form proxy ada kolom *Lokasi proxy*: pilih dari lokasi custom yang tersimpan atau lokasi aktif (tambah lokasi lewat menu Lokasi: peta, pencarian Nominatim, nama tempat Indonesia).
- **Saran di profil**: dropdown proxy di Edit profil diurutkan dari yang terdekat ke lokasi aktif, dengan jarak (km). ★ menandai yang terdekat. Proxy tanpa lokasi tetap ada di bawah dengan urutan aslinya.
- **Isian manual** tetap ada: kolom *Proxy (host:port)* di Edit profil.
- Kolom *Model perangkat* diberi label *Nama / model perangkat HP*.
- File baru: `lib/services/proxy_catalog.dart`, `test/proxy_catalog_test.dart`. Diubah: `proxy_entry.dart`, `proxy_manager_screen.dart`, `profile_edit_screen.dart`.
- **Belum dikerjakan**: menggabungkan menu profil yang fungsinya dobel, mengisi zona waktu profil otomatis dari lokasi, dan menyalin lokasi ke profil dalam satu tombol. Kode belum dikompilasi.

## Baru (belum diberi nomor versi): pilihan model GPT dan DeepSeek
- Pengaturan → Kopilot AI sekarang punya tombol cepat: Otomatis, GPT-4o, GPT-4.1 mini, GPT-5 mini, DeepSeek V3.1, dan DeepSeek R1. Semua lewat provider AI yang dipilih.
- Model lain bisa diketik langsung di kolom *Model AI* dengan ID model provider terpilih.
- **Manus tidak dimasukkan**: Manus adalah produk agen, bukan model yang tersedia lewat provider AI yang dipilih. Integrasinya butuh API Manus sendiri, yang berbeda jalurnya.
- **Catatan jujur**: ID model di daftar ini belum diuji langsung ke provider AI yang dipilih dari sandbox. Kalau ada yang 404, ganti ID-nya.
- File baru: `lib/models/ai_model_presets.dart`. Diubah: `settings_screen.dart`.

## Baru (belum diberi nomor versi): Edit halaman di WRT Web, hanya situs milik sendiri
- **Apa**: AI bisa mengusulkan perubahan pada halaman yang sedang dibuka di WRT Web: mengubah teks elemen, menyembunyikan elemen, atau menyisipkan CSS. Perubahan langsung terlihat di halaman.
- **Hanya situs milik kamu**: perubahan ditolak kecuali domain halaman ada di daftar *situs milik saya*. Daftar kosong berarti tidak ada situs yang bisa diedit. Subdomain ikut tercakup.
- **Batas**: maksimal 20 perubahan per usulan, 50 elemen per selector. Tidak ada eval kode bebas, tidak ada akses cookie atau penyimpanan, tidak ada pengiriman formulir.
- **Diblokir**: selector yang menyentuh kolom isian, formulir, tombol, skrip, iframe, atau elemen yang tampak seperti kata sandi, OTP, kartu, token, atau login. CSS dengan `url(`, `@import`, `expression(`, atau `javascript:` juga ditolak.
- **Batalkan**: setiap perubahan dicatat di halaman dan dibatalkan semuanya lewat tombol batalkan.
- **Tidak permanen**: perubahan hanya ada di halaman yang sedang terbuka dan tidak disimpan ke server situs. Untuk perubahan permanen, ubah kode di server milik kamu sendiri.
- **Mode otomatis**: tetap sama dengan Mode Agen. Aksi biasa boleh berjalan otomatis bila dinyalakan. Aksi sensitif selalu ditanya.
- **File baru**: `lib/services/page_editor.dart`, `test/page_editor_test.dart`.
- **Cara pakai**: di WRT Web, buka menu lalu pilih *Edit halaman (situs milik saya)*. Nyalakan *Situs ini milik saya*, tulis perubahan yang diinginkan, minta usulan AI, periksa pratinjau, lalu *Terapkan*. *Batalkan semua perubahan* mengembalikan halaman.
- **Daftar situs milik saya**: disimpan di penyimpanan lokal (`wrt_owned_sites`). Isi halaman hanya dikirim ke AI bila *Baca halaman* aktif.
- **File tambahan**: `lib/services/page_edit_flow.dart` (panggilan AI satu kali), `lib/widgets/page_edit_sheet.dart` (lembar pratinjau), disambung ke `webview_screen.dart`, `app_state.dart`, dan `prefs_keys.dart`.
- **Catatan jujur**: belum dikompilasi dan belum diuji di perangkat. Sandbox tidak punya Flutter atau Dart. Jalankan `flutter analyze` dan `flutter test` sebelum dipakai.

## Baru di v1.29.0: AI tidak lagi memakai koneksi langsung bila ada proxy
- Sebelumnya permintaan Kopilot dan Agen ke provider AI yang dipilih selalu langsung (provider AI yang dipilih melihat IP asli). Kini ikut proxy HTTP sesi/profil, gagal tertutup.
- Proxy SOCKS5/https: AI diblokir. Tanpa proxy sama sekali: tetap langsung.
- Laporan menambah nama cookie dan status kolom form, tanpa nilainya.
- Belum dikompilasi atau diuji di perangkat.

## Baru di v1.28.0: analisa AI lebih dalam
- AI menerima header respons (HEAD), isi skrip inline dan se-origin (maks 12.000 karakter), serta nama parameter URL.
- Halaman login: masuk sendiri di WRT Web, lalu ketuk *Analisa halaman*.
- Tetap tidak dikirim: nilai isian, nilai kueri, cookie, token CSRF. Rahasia di skrip disamarkan sebisanya (tidak dijamin lengkap).
- Batas: kode sumber server dan skrip lintas-origin tidak terbaca. Belum dikompilasi.

## Baru di v1.27.0: Analisa situs (tempel URL, baca, analisa, perbaiki)
Di Kopilot (WRT Web) sekarang ada tiga jalur, dipakai sendiri-sendiri atau digabung:
1. **Kode & error (situs milikmu)**: laporan dari halaman: judul/lang/doctype/viewport, skrip pemblokir render, gambar tanpa alt/ukuran/berlebihan/rusak, kolom tanpa label, kata sandi di http, mixed content, `target=_blank` tanpa `rel`, waktu muat (TTFB/DCL/load), sumber daya paling lambat/besar, domain pihak ketiga, pesan error/peringatan konsol, galat muat jaringan, dan HTML yang dipangkas. AI menjawab dengan temuan + perbaikan berupa potongan kode.
2. **Privasi WRT**: skrip membaca apa yang DILIHAT situs (UA, platform, bahasa, zona waktu, layar, core, memori, WebRTC, webdriver, WebGL, userAgentData). WRT membandingkannya dengan profil aktif secara otomatis (bukan tebakan AI), lalu AI menjelaskan dan menyebut kolom profil yang harus diubah (Model perangkat, User-Agent manual, Platform, Timezone, Lebar/Tinggi, Cores, Memory, Canvas seed, Blokir WebRTC, Proxy).
3. **Eksekusi**: bila perbaikan butuh klik/isian, AI menulis satu baris `TUGAS AGEN: ...`; muncul tombol "Kerjakan di halaman" yang membuka Mode Kerjakan (tiap langkah tetap perlu persetujuan).
- **Cara pakai**: di Kopilot, tempel URL di kolom chat (boleh disertai pertanyaan), atau ketuk chip *Analisa halaman / Kode & error / Privasi WRT* untuk halaman yang sedang terbuka. URL baru hanya dibuka setelah kamu menekan *Buka & analisa*.
- **Privasi**: URL dibuka di WebView WRT (profil, fingerprint, proxy tetap berlaku), tidak diunduh dari luar. Ke AI tidak dikirim: kueri/fragmen URL, nilai kolom isian, isi skrip, token CSRF. Laporan tetap dikirim ke provider AI yang dipilih.
- **Batas**: hanya sisi front-end yang terlihat. Kode server dan header HTTP tidak terlihat. Situs yang butuh login tidak dianalisa lewat URL saja.
- **File baru**: `lib/services/page_report.dart`, `test/page_report_test.dart`.
- **Catatan jujur**: belum dikompilasi/dijalankan (tanpa Flutter di sandbox). Sintaks semua skrip JS sudah diperiksa dengan Node, tetapi belum diuji pada DOM nyata. Jalankan `flutter analyze` dan `flutter test`, lalu coba di HP dengan situs sendiri.

## Baru di v1.26.1: audit tampilan (teks/kolom/tombol/ikon/animasi)
Hasil audit lewat kode (belum dijalankan di perangkat):
- **Daftar pilihan terpotong**: sheet "Pilih profil" (WRT Web dan Pengaturan) dan sheet aksi aplikasi (WRT Droid) memakai kolom tanpa gulir; dengan banyak profil atau layar pendek item bawah terpotong. Kini dapat digulir.
- **Dialog**: 11 dialog diberi `scrollable: true` agar isi panjang/font besar tidak meluap.
- **Orb AI menutupi baris terakhir**: jarak bawah daftar WRT Web dan kisi aplikasi WRT Droid dinaikkan 88 -> 150.
- **Kisi aplikasi**: tinggi kartu mengikuti ukuran font (`mainAxisExtent`), bukan rasio tetap, sehingga nama aplikasi tidak terpotong di font besar.
- **Baris chip** (pilih HP, aset): tinggi 44 mengikuti ukuran font.
- **Teks dalam Row**: judul "Aplikasi di ponsel" dan teks "Merekam" diberi Flexible + elipsis.
- **Animasi**: splash kini patuh pengaturan "Hapus animasi" (sebelumnya cincin berputar terus). Animasi lain sudah patuh dan semua controller sudah di-dispose.
- Tidak ada masalah ditemukan pada: dispose controller, jeda animasi saat app di latar (partikel), penanganan keyboard pada form proxy/skenario/pencarian HP, rotasi (configChanges).

## Baru di v1.26.0: Mode Agen (AI mengerjakan tugas di WRT Web dan WRT Droid)
AI sekarang tidak hanya menjawab: ia bisa **mengetuk, mengisi kolom, menggulir, kembali, dan membuka aplikasi** untuk menyelesaikan tugas yang kamu tulis (mis. "cari harga X di situs ini", "buka aplikasi Y lalu masuk ke menu Z").
- **Cara pakai**: Pengaturan → Kopilot AI → nyalakan *Mode Agen*. Di WRT Web: buka Kopilot, ketuk chip *Mode Kerjakan*, tulis tugas. Di WRT Droid/aplikasi lain: tombol AI melayang → ketuk bilah *Mode Tanya* hingga jadi *Mode Kerjakan*, tulis tugas. Butuh izin Aksesibilitas "WRT AI" (WRT Droid) dan API key provider AI yang dipilih.
- **Cara kerja**: AI membaca daftar elemen bernomor, memilih SATU aksi per langkah (JSON), WRT menjalankannya, lalu diulang (maks 12 langkah). WRT Web memakai skrip halaman; WRT Droid memakai layanan Aksesibilitas (`canPerformGestures` ditambahkan).
- **Pengaman**: mati secara bawaan; tiap langkah menunggu tombol *Izinkan*; mode otomatis opsional, tetapi langkah sensitif (bayar, beli, kirim, hapus, login, instal, dst.) **selalu** ditanya; tombol Stop; berhenti bila panel ditutup/AI dimatikan atau agen berputar di langkah sama; kolom kata sandi ditolak (di skrip halaman dan layanan); pengaturan sistem, pemasang aplikasi, izin, dan Play Store tidak bisa dioperasikan; WRT sendiri bisa dioperasikan hanya dengan persetujuan tiap langkah; isi layar/halaman diperlakukan sebagai data (bukan perintah) agar tahan prompt injection; WRT Web tidak punya aksi "navigate" bebas, pindah halaman hanya lewat mengetuk tautan sehingga tetap melewati penjagaan IP/proxy.
- **Batas yang disengaja (pengaman, bukan celah)**: Mode Agen **sengaja tidak bisa** mengoperasikan:
  - **pengaturan sistem** (`com.android.settings`);
  - **pemasang aplikasi** (`com.android.packageinstaller`, dan varian Google/Samsung), sehingga AI tidak bisa memasang atau menghapus APK;
  - **izin** (`com.android.permissioncontroller`, dan varian Google);
  - **Play Store** (`com.android.vending`) dan **SystemUI** (`com.android.systemui`);
  - **WRT sendiri** (paket aplikasi ini) **bisa** dioperasikan AI sejak perubahan ini, tetapi **setiap ketukan, isian, dan gulir di layar WRT meminta izinmu**, meski mode otomatis aktif. AI tetap tidak bisa membuka pemasang, pengaturan, atau izin.
  Daftar ini ada di `BLOCKED_PKGS` pada `access/WrtAccessibilityService.kt` dan dijaga di dua tempat (pemilihan layar dan pembukaan aplikasi). Layar yang diblokir tidak dibaca dan tidak diketuk. Perubahan yang melonggarkan daftar ini hanya boleh dilakukan setelah ditinjau dan dicatat di README.
- **File baru**: `overlay/AiAgent.kt`, `overlay/ScreenMetrics.kt`, `lib/services/agent_core.dart`, `lib/services/web_agent.dart`, `test/agent_core_test.dart`.
- **Catatan jujur**: ditulis tanpa Flutter/Kotlin/Android SDK di sandbox, belum dikompilasi/dijalankan. Jalankan `flutter analyze`, `flutter test`, `flutter build apk`. Uji di perangkat: tiap aplikasi menamai elemennya berbeda, jadi akurasi bergantung pada aplikasi dan model; game/tampilan tanpa teks tidak terbaca. Model gratis sering gagal menjawab JSON yang valid; pakai model yang patuh format.

## Baru di v1.25.1: perbaikan bagian AI yang terpotong
- **Panel AI melayang (Android)**: ukuran dihitung dari area layar yang benar-benar bisa dipakai (di luar status bar dan bilah navigasi) dan dihitung ulang saat layar diputar; sebelumnya tinggi tetap 56% layar sehingga judul/kolom ketik terpotong di mode mendatar. Saat mengetik di layar pendek, chip konteks dan tombol cepat disembunyikan sementara agar keyboard tidak menutupi. Chip konteks diberi elipsis, tombol cepat tidak lagi terpotong, gelembung obrolan memakai lebar panel.
- **Jawaban AI terpotong**: bila model berhenti karena batas panjang (`finish_reason=length`) kini ada catatan "Jawaban terpotong... ketik lanjutkan" (panel melayang dan Kopilot di dalam app). Galat di tengah streaming tidak lagi menghapus jawaban sebagian. Batas baca 45 dtk dinaikkan ke 120 dtk untuk model yang antre/lambat. Riwayat yang dikirim selalu diawali pesan pengguna.
- **Konteks layar/halaman terpotong**: bila teks layar/halaman melebihi batas (8000 karakter untuk layar, 6000 untuk WRT Web) atau terlalu banyak elemen, AI diberi tahu bahwa isinya sebagian supaya tidak mengarang bagian yang tidak terbaca. Batas per elemen dinaikkan 600 -> 1200 karakter.
- **Tombol melayang**: dock dan panel status dijaga tetap di dalam layar (saat digeser dan setelah diputar), tidak bisa lagi hilang di luar layar. Cincin ikon diberi ruang agar tidak terpotong saat efek pantul.
- **Flutter**: lembar Kopilot menyembunyikan tab/chip saat keyboard terbuka di layar pendek, label tab "Diagnosa" dipendekkan di layar sempit/font besar; ujung bintang ikon AI tidak lagi keluar dari kotak; subjudul AppBar Home dan WRT Web diberi elipsis (aksi AI menyempitkan judul).
- **Catatan jujur**: ditulis tanpa Flutter/Kotlin/Android SDK di sandbox, jadi belum dikompilasi atau dijalankan. Jalankan `flutter analyze`, `flutter test`, `flutter build apk`, lalu uji di perangkat nyata: putar layar saat panel terbuka, ketik dengan keyboard di mode mendatar, geser tombol melayang ke tepi, dan jawaban panjang.

## Baru di v1.25.0: AI di atas web/aplikasi lain + ikon animasi
- **Tombol AI melayang tetap ada** di atas WRT Web, WRT Droid, dan aplikasi/situs lain selama overlay aktif (Pengaturan → Kopilot AI → *Tombol AI melayang*). Ketuk tombol AI: panel obrolan terbuka di atas aplikasi yang sedang dibuka. Saat WRT sendiri di depan, tombol yang sama membuka Kopilot di dalam app.
- **Tombol on/off AI** di tiga tempat, selalu sinkron: tombol daya di bawah tombol AI melayang, tombol daya di AppBar (Home dan WRT Web), dan tombol daya mini di atas orb AI. AI mati = panel tertutup dan layar tidak dibaca sama sekali.
- **AI membaca yang sedang dibuka**
  - *WRT Web*: URL, judul, dan teks halaman (salinan tanpa input/textarea/select, jadi kolom kata sandi tidak ikut) saat Anda bertanya. Sakelar chip "Membaca: situs" di panel Kopilot.
  - *Aplikasi/situs lain (APK, Chrome, dll.)*: lewat layanan **Aksesibilitas "WRT AI (baca layar)"** yang harus Anda aktifkan sendiri di Pengaturan Android. Membaca nama aplikasi, URL bilah alamat peramban, dan teks terlihat. Kolom kata sandi dan semua kolom isian dilewati. Pembacaan hanya terjadi saat Anda mengirim pertanyaan; layanan tidak memantau isi layar terus-menerus.
  - Teks yang terbaca dikirim ke provider AI yang dipilih bersama pertanyaan Anda. Isi layar diperlakukan sebagai data (bukan perintah) di prompt untuk mengurangi prompt injection dari halaman web.
  - Android 13+ dapat menahan izin Aksesibilitas untuk APK sideload: Info aplikasi WRT → ⋮ → *Izinkan setelan terbatas*.
- **Ikon baru**: ikon tombol AppBar, bilah alat WebView, dan bilah bawah memakai gradien dan efek pantul saat diketuk; ikon AI berupa kilau berdenyut, tombol daya menyala hijau berpendar, tombol melayang Android (AI, daya, GPS) digambar vektor dengan cincin berputar/riak. Semua patuh pengaturan "kurangi animasi".
- Kode: `lib/widgets/pro_icons.dart`, `android/.../overlay/{AiPanel,DockIconView,AiPrefs}.kt`, `android/.../access/WrtAccessibilityService.kt`. Test: `test/pro_icons_test.dart`.
- **Catatan jujur**: perubahan ini ditulis tanpa Flutter/Android SDK di sandbox, jadi belum dikompilasi atau dijalankan. Jalankan `flutter analyze`, `flutter test`, `flutter build apk`, lalu uji di perangkat nyata (panel melayang + keyboard, pembacaan layar Chrome, tombol daya sinkron).

## Fitur jaringan dan status implementasi
- **Setting jaringan** (Semua fitur → Setting jaringan, juga di layar Setting profil): pilih mode **Tanpa VPN** atau **VPN lokal**, pilih IP keluar dari katalog proxy (Daftar proxy, atau tambah manual), dan pilih DNS publik (Cloudflare, Google, Quad9, AdGuard, OpenDNS, CleanBrowsing, atau ketik sendiri)
  - Tanpa VPN: proxy hanya untuk WRT Web (semua skema proxy). DNS tidak bisa diatur per aplikasi; layar menyediakan nama host Private DNS untuk disalin ke pengaturan HP
  - **SOCKS5 + VPN lokal**: mesin tun2socks native Hev meneruskan rute IPv4 dan IPv6 perangkat melalui SOCKS5, termasuk kredensial dari penyimpanan aman. Server SOCKS5 harus mendukung UDP untuk aplikasi yang memakai UDP. Aplikasi WRT sendiri dikecualikan agar koneksi ke server proxy tidak berputar kembali ke VPN; WRT Web memakai proxy profilnya sendiri. ICMP/ping tidak diteruskan dan akses jaringan lokal mungkin tidak tersedia.
  - **Tanpa SOCKS5**: VPN lokal tetap pada jalur DNS IPv4 UDP/53 dan proxy HTTP sistem Android (10+) tanpa login. Hanya aplikasi yang mengikuti proxy sistem yang memakai IP proxy; aplikasi lain tetap memakai IP jaringan biasa. DNS lewat TCP/53 dan IPv6 tidak ditangani pada jalur DNS-only. Private DNS dengan nama host tertentu dapat memilih resolvernya sendiri. HTTPS dan proxy HTTP berlogin hanya berlaku di WRT Web.
  - **Blokir iklan/pelacak**: sakelar memilih resolver DNS AdGuard; perlu VPN lokal untuk menerapkan resolver lewat aplikasi, atau atur Private DNS Android. Penyaringan DNS tidak memblokir semua iklan dan dapat dipengaruhi VPN/Private DNS lain.
  - **Kecepatan jaringan ringkas** di header WRT Web/WRT Droid menghitung perubahan byte RX/TX agregat perangkat per detik; bukan estimasi bandwidth maksimum dan bukan percepatan jaringan.
  - **Pembaruan GitHub**: aplikasi memeriksa GitHub Releases saat layar utama dibuka, bila repo pemilik/nama sudah disetel di layar Pembaruan. Pengguna tetap menekan untuk mengunduh/memasang; pemasang Android meminta persetujuan. Workflow CI membangun APK debug pada push/PR, tetapi artefak CI bukan rilis otomatis untuk pengguna dan pembaruan senyap memerlukan penandatanganan/kebijakan distribusi yang sesuai.
  - **Unduhan media Web**: tautan langsung berkas audio/video yang diketuk dan unduhan berkas yang dimulai situs dikirim ke Download Manager Android, disimpan di folder Download dan ditampilkan sebagai notifikasi sistem. Hanya URL HTTP/HTTPS langsung; stream playlist tersembunyi, DRM, dan ekstraksi dari layanan pihak ketiga tidak didukung. Jika proxy profil aktif, unduhan diblokir demi mencegah IP asli bocor karena Download Manager tidak mengikuti proxy WebView.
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
  - Uji latensi (DNS + sambung + respons pertama, 3 percobaan) ke gstatic, Cloudflare, provider AI yang dipilih
  - Cek IP publik perangkat (Cloudflare, cadangan ipify) — koneksi langsung, bukan lewat proxy WebView
  - **Log galat WebView** (galat halaman dan sub-resource, URL tanpa query, hanya di memori)
  - Temuan otomatis + **tombol perbaikan**: buka pengaturan jaringan/Private DNS, lepas proxy profil, hapus cookie & cache, cek IP di WebView (lewat proxy profil), hapus log, uji ulang
  - Salin laporan, atau "Tanya Kopilot" (IP disamarkan, tanpa URL/proxy)
- Native: `webViewInfo` (versi WebView + dukungan proxy) dan `openNetworkSettings`

## v1.9
- **Kopilot AI (provider AI yang dipilih)**: tombol melayang di layar utama membuka obrolan streaming. Isi API key dan model di Pengaturan → Kopilot AI. Saklar on/off di sana menyembunyikan tombolnya. Riwayat obrolan hanya di memori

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

## Model gratis per provider (13 Des 2026)
- Groq: `openai/gpt-oss-120b` (bawaan) dan `openai/gpt-oss-20b`; Llama 3.3 70B sudah dimatikan Groq (16 Agu 2026).
- Gemini: `gemini-3.8-flash` (bawaan) dan `gemini-3.5-flash-lite`; model 2.5 Flash/Pro sudah dipensiunkan (1 Des 2026).
- OpenAI: tidak diubah (tidak ada model GPT yang dihargai gratis). Cloudflare Workers AI: tidak diubah.
- ID lama yang tersimpan di perangkat diganti otomatis. Belum dikompilasi atau diuji ke API asli.

## Provider NVIDIA NIM
- Key dari build.nvidia.com (awalan `nvapi-`), isi di Pengaturan → Kopilot AI → NVIDIA NIM.
- Bawaan `z-ai/glm-5.3-flash`. Daftar model gratis NVIDIA sering berubah; model yang dipensiunkan membalas HTTP 410.
- Tier gratis hanya untuk uji coba (bukan produksi) dan NVIDIA mencatat prompt serta jawaban.

## Baru: kapsul "WRT" di tepi layar dibuang + kolom chat AICC bisa langsung menjalankan perintah
- **Kapsul "WRT" yang melayang di tepi kiri layar dan tidak bereaksi saat diketuk** bukan overlay buatan WRT (tidak ada kode yang menggambarnya; badge W ENGINE sudah menggantikan tombol logo WRT lama). Itu pintasan tombol Aksesibilitas bawaan Android untuk layanan "WRT AI (baca layar)". Perbaikan: `WrtAccessibilityService.removeFloatingShortcut` membuang entri WRT sendiri dari daftar tombol pintasan (hanya jalan bila izin `WRITE_SECURE_SETTINGS` diberikan lewat adb: `adb shell pm grant com.frostbyte.wrt android.permission.WRITE_SECURE_SETTINGS`); tanpa izin itu, Pengaturan → "Buang tombol WRT di tepi layar" membuka panduan ke Pengaturan Aksesibilitas. Pintasan tombol volume dan fitur lain tidak disentuh.
- **Kolom tulis AICC (di luar dan di dalam WRT)**: sebelumnya perintah macet diam-diam karena tiga prasyarat bawaan serba mati (AICC, Mode Agen, layanan Aksesibilitas) dan tiap kekurangan menyuruh pengguna berputar ke Pengaturan. Kini Mode Agen diizinkan lewat satu tombol "✔ Izinkan & jalankan" di kartu pemberitahuan (pengguna sendiri yang mengetuk), tugas langsung berjalan; di dalam WRT satu dialog menyalakan AICC, Mode Agen, dan baca layar sekaligus. Izin Mode Agen dari panel native juga disinkronkan ke sisi Flutter. Layanan Aksesibilitas tetap harus dinyalakan pengguna di Android, dan pesannya kini menjelaskan langkahnya.
- **Catatan jujur**: belum dikompilasi atau diuji di perangkat (tanpa Flutter/Kotlin SDK di sandbox). Jalankan `flutter analyze`, `flutter test`, build APK, lalu uji: (1) kapsul WRT hilang atau panduan muncul, (2) di luar WRT ketuk AICC → PIN → tulis tugas → izinkan → tugas jalan, (3) di dalam WRT mode Kerjakan → dialog izin → tugas jalan.
