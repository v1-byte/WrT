# Identity Shield

Aplikasi Android untuk privasi dan pengujian situs milik sendiri. URL dijalankan dalam WebView privat di dalam aplikasi; pengaturan identitas tidak mengubah sistem operasi atau aplikasi lain. Fitur lokasi terpisah dapat menerbitkan lokasi uji kustom melalui provider Android setelah pengguna memilih WRT sebagai aplikasi lokasi mock.

Panduan alur penggunaan dan menjalankan kedua produk tersedia di [WRT-WEB-DROID-RUNBOOK.md](WRT-WEB-DROID-RUNBOOK.md). Catatan penting: source WRT Web tidak tersedia dalam proyek ini; dokumentasinya membedakan alur target Web dari fitur Droid yang benar-benar ada.

## Fitur

- Profil WebView yang dapat diedit atau diacak: alias profil lokal, User-Agent, bahasa, zona waktu, platform, ukuran layar, core CPU, RAM, dan seed canvas.
- Panel saran tampil sebelum kolom profil: menjelaskan format proxy dan batas IP, serta menyediakan tombol preset dasar yang benar-benar menyimpan pengaturan profil yang direkomendasikan. User-Agent kosong mengembalikan nilai bawaan WebView.
- Perlindungan WebRTC dapat diaktifkan atau dimatikan di profil. Saat aktif, WebRTC diblokir melalui skrip browser; jika WebView tidak mendukung skrip document-start, JavaScript halaman dimatikan sebagai alternatif.
- Izin kamera/mikrofon/tangkapan layar ditolak. WebView hanya dapat meminta lokasi setelah provider lokasi kustom aktif, izin lokasi Android untuk WRT diberikan, dan pengguna menyetujui permintaan situs HTTPS. Cookie pihak ketiga diblokir dan sesi dibersihkan saat identitas diganti serta browser ditutup.
- JavaScript juga dapat dimatikan per profil; sebagian situs mungkin tidak berfungsi.
- Proxy WebView opsional menggunakan endpoint milik pengguna. Jika pemasangan proxy tidak didukung atau gagal, halaman tidak dimuat langsung.
- Hardening browser: hanya URL HTTP/HTTPS dengan host dan port yang valid diterima; scheme eksternal dan URL berkredensial ditolak, sertifikat TLS bermasalah dibatalkan, mixed content/file-origin access/window pop-up dibatasi, dan Safe Browsing diaktifkan.
- Profil tersimpan dibatasi panjang/rentang nilainya dan dipulihkan ke default jika JSON rusak. Parser proxy memeriksa label host, IPv6, dan rentang port; endpoint yang tidak valid tidak memicu fallback langsung.
- Hasil pemeriksaan IP hanya menerima teks IPv4/IPv6 literal berukuran terbatas; pengalihan HTTP dinonaktifkan, timeout diberlakukan, dan koneksi selalu ditutup.
- Ikon melayang: ketuk untuk membuat identitas baru dan memuat ulang, tekan lama untuk menutup, geser untuk memindahkan.
- Daftar aplikasi terinstal yang memiliki ikon peluncur, pencarian, dan tombol Buka. Aplikasi target dibuka sebagai aplikasi Android terpisah; dengan izin overlay, ikon Identity Shield dapat terlihat di atas aplikasi tersebut.
- Menerima tautan HTTP/HTTPS melalui Android **Bagikan / Buka dengan Identity Shield** (atau membagikan teks URL) dan membukanya di WebView privat aplikasi ini.
- Pemeriksaan IP perangkat melalui `api.ipify.org` tersedia dengan penjelasan bahwa pemeriksaan tersebut tidak melalui proxy WebView.
- Tes IP proxy membuat permintaan HTTPS terpisah melalui endpoint HTTP `host:port` yang diisi pengguna. Hasilnya membuktikan endpoint proxy dapat menjangkau layanan tes, bukan bahwa semua trafik WebView bebas kebocoran.
- Panel status membedakan konfigurasi WebRTC, proxy, IP langsung, dan IP via proxy; hasil konfigurasi bukan sertifikasi keamanan.
- Beranda memiliki ringkasan konfigurasi WebRTC, JavaScript, proxy, status VPN sistem, dan cakupan perlindungan. Status selalu diberi batas yang jelas: konfigurasi bukan bukti bebas kebocoran atau sertifikasi keamanan.
- Beranda membedakan WRT Web (belum tersedia pada source ini) dari WRT Droid (WebView internal saja), beserta cakupan dan status fitur masing-masing.
- Provider lokasi kustom sistem Android menerbitkan koordinat pilihan melalui test provider `GPS_PROVIDER` selama service foreground aktif. Pengguna harus memilih WRT Droid di Opsi developer sebagai aplikasi lokasi mock; aplikasi Android lain yang memiliki izin dan membaca layanan lokasi Android mungkin menerima koordinat itu. Android menandainya sebagai mock dan aplikasi dapat mendeteksi atau mengabaikannya.
- Browser WRT Droid menyediakan kolom alamat, navigasi kembali/maju, muat ulang, status sesi, dan kontrol akhiri sesi. Saat ditutup, aplikasi membersihkan cookie, Web Storage, cache, riwayat, dan data form yang dikelola WebView; data di situs/server atau sistem tidak dapat dihapus.
- Diagnostik DNS melakukan resolusi nama melalui resolver sistem Android dan menampilkan hasil/waktu tanpa mengklaim dapat mengenali resolver atau membuktikan tidak ada DNS leak. Tes IPv6 menghubungi endpoint HTTPS IPv6-only dan hanya menggambarkan koneksi aplikasi ke endpoint itu.
- Panel lokasi menerima koordinat kustom dan memberi kontrol mulai/henti provider sistem Android. WebView WRT tetap menolak secara default; akses situs membutuhkan provider aktif, izin lokasi runtime untuk WRT, HTTPS, dan persetujuan pengguna. APK lain tetap mengelola izinnya sendiri. Lokasi mock bukan posisi fisik, tidak mengubah sinyal GNSS, dan tidak menjamin aplikasi lain memakai koordinat tersebut.
- Pengaturan WebRTC dan JavaScript tersedia pada bagian dasar; identitas browser dan endpoint proxy berada pada bagian lanjutan agar pemula tidak langsung berhadapan dengan opsi teknis.
- Tombol **Pulihkan profil default** meminta konfirmasi terlebih dahulu, menghapus endpoint proxy yang tersimpan, dan hanya mengubah profil WebView WRT—bukan setelan Android.
- Tema visual **Putih/Kaca** dan **Gelap/Putih** dapat diganti dari beranda dan pilihan disimpan lokal. Panel memakai permukaan semi-transparan, gradasi lembut, garis tepi, dan kontras teks; efek ini glass-inspired, bukan blur kaca nyata.
- Tombol untuk membuka Pengaturan Android bagi **Private DNS** dan info/nama perangkat (jika kontrol tersebut tersedia pada versi/vendor). Perubahan dilakukan sendiri di Android, bukan dengan spoof/ubah diam-diam oleh WRT.

## Kebijakan privasi inti

Aturan identitas browser berlaku pada WebView aplikasi ini saja. Daftar aplikasi terinstal hanya meluncurkan aplikasi lain secara normal; aplikasi tersebut tidak dijalankan di dalam container dan pengaturan identitas/WebRTC/proxy Identity Shield tidak diterapkan ke sana. Provider lokasi mock terpisah dapat menerbitkan koordinat pada layanan lokasi Android, tetapi aplikasi target masih memerlukan izinnya sendiri dan dapat mendeteksi atau menolak lokasi mock. Untuk link web yang dibagikan atau dibuka secara eksternal, pilih **Buka dengan Identity Shield** agar halaman tersebut dimuat di WebView privat ini; navigasi internal yang ditangani sendiri oleh APK lain tidak dapat dialihkan atau diubah oleh Identity Shield. Ikon melayang dapat tampil di atas aplikasi lain bila izin overlay diberikan. Izin media tetap ditolak; geolokasi WebView hanya tersedia dengan provider aktif, izin lokasi Android, origin HTTPS, dan persetujuan pengguna. Cookie pihak ketiga diblokir dan sesi dibersihkan di WebView ini; pemblokiran WebRTC dapat dipilih di profil. Aplikasi tidak mengubah Android ID, IMEI, model perangkat, header Client Hints, alamat IP sistem, maupun fingerprint TLS/JA3. Proyek ini tidak menyediakan VPN sistem/tunnel aktif; implementasi VPN memerlukan protokol, konfigurasi server, kredensial pengguna, routing/DNS/IP yang lengkap, dan pengujian khusus. Gunakan VPN eksternal yang dikelola sendiri bila memerlukan routing sistem. Pengacakan profil tidak menjamin anonimitas dan tidak menghapus fingerprint perilaku. Koneksi proxy dapat dikenali atau dibatasi oleh situs. Jika request utama gagal ketika proxy aktif, aplikasi menghentikan pemuatan dan tidak mencoba fallback langsung; uji juga putus koneksi proxy pada perangkat sasaran.

Alias profil yang dapat diedit adalah nama lokal di WRT, bukan nama perangkat Android. IP publik ditentukan operator/jaringan atau server proxy/VPN; WRT tidak dapat menulis IP arbitrer. Pengguna dapat memasukkan endpoint proxy untuk WebView atau membuka halaman Private DNS Android untuk memilih penyedia yang didukung OS. Domain pada endpoint proxy adalah alamat proxy, bukan pengganti DNS sistem.

Perlindungan WebRTC menggunakan mekanisme WebView; saat skrip document-start tidak tersedia, JavaScript dimatikan sebagai alternatif. Izin media tetap ditolak. Geolokasi WebView dibatasi ke provider aktif, izin runtime, HTTPS, dan persetujuan per situs. Uji perilaku pada perangkat sasaran. JavaScript yang dimatikan dapat membuat situs tidak berfungsi; server tetap menerima permintaan jaringan dan dapat mengamati pola navigasi. Tombol cek IP menghubungi layanan pihak ketiga lewat koneksi aplikasi langsung dan mengungkap alamat IP koneksi perangkat kepada layanan tersebut; tombol ini bukan tes proxy.

## Sinyal yang masih bisa terdeteksi

Empat poin yang diberikan tetap relevan meskipun sebagian identitas browser disamarkan:

1. **WebRTC leak.** WebRTC dapat mencoba jalur koneksi langsung dan berpotensi mengekspos alamat jaringan. Aktifkan pemblokiran WebRTC di profil. Jika WebView tidak mendukung skrip document-start, aplikasi mematikan JavaScript halaman sebagai alternatif. Proxy WebView bukan VPN sistem; uji pada perangkat dan versi WebView sasaran.
2. **TLS / JA3 fingerprint.** Pola TLS handshake dapat mengungkap keluarga stack Android/WebView. Mengubah User-Agent tidak mengubah fingerprint TLS, dan proxy biasa umumnya hanya mengubah rute/IP.
3. **Behavioral fingerprint.** Ritme mengetik, jeda klik, kecepatan scroll, dan gerakan dapat dikorelasikan. Pengacakan profil browser tidak menyamarkan pola perilaku.
4. **Reputasi IP proxy.** Situs dapat mengenali atau membatasi proxy gratis, datacenter, maupun IP bersama. Proxy yang berhasil mengubah alamat yang terlihat tidak menjamin alamat tersebut dianggap residensial atau tidak diblokir.

Catatan: daftar dari pengguna berisi empat poin, bukan lima; poin kelima belum diberikan.

## Verifikasi dan pemecahan masalah

Workflow GitHub Actions yang tersedia menjalankan tes unit (parser endpoint, sanitizer profil, URL policy, pemeriksaan IP, dan validasi koordinat), membangun APK debug, dan menjalankan tes Android tersambung pada emulator API 35; workflow rilis terpisah membutuhkan signing secrets milik pemilik proyek. Berkas workflow bukan bukti bahwa CI sudah dijalankan atau lulus untuk salinan ini. Tes emulator yang dikonfigurasi bukan pengujian provider lokasi di perangkat nyata, jaringan/VPN, atau jaminan kompatibilitas semua perangkat.

Sebelum distribusi, jalankan tes di perangkat Android nyata: (a) WebRTC aktif/nonaktif dan fallback JavaScript, (b) IP langsung dibanding IP proxy, (c) proxy tak tersedia/terputus tanpa fallback langsung, (d) izin media dan geolokasi WebView, (e) provider lokasi mock—izin developer, mulai, pembaruan koordinat, deteksi `isMock`, penghentian dan pemulihan provider GPS, (f) penghapusan cookies, local storage, cache, riwayat dan data form, (g) launcher/overlay, dan (h) tautan Bagikan. Pastikan pula bahwa aplikasi lain yang dipakai untuk uji memberi izin lokasi dan membaca provider Android. Untuk kendala koneksi, periksa format endpoint `host:port`, pastikan layanan proxy milikmu menerima koneksi HTTPS, lalu bandingkan hasil tes proxy terpisah dengan IP langsung. Kegagalan tes tidak berarti identitas sistem berubah. Status WebRTC adalah status konfigurasi—bukan tes kebocoran jaringan.

Gunakan aplikasi untuk privasi serta pengujian situs milik sendiri dan patuhi aturan situs tujuan. Tidak ada jaminan anonimitas atau perlindungan menyeluruh terhadap seluruh teknik pelacakan.

## Build

Buka proyek di Android Studio, sinkronkan Gradle, lalu build varian `debug`. Workflow GitHub Actions juga membangun APK debug.

### Bagian APK yang ditambahkan
- Ikon launcher adaptif dan ikon bulat Identity Shield untuk Android 8.0 ke atas.
- Identity Shield terdaftar sebagai pilihan aplikasi **Home** Android; pengguna dapat membuka Pengaturan Home dari aplikasi untuk memilih launcher default. Daftar aplikasi sekarang memakai grid ikon yang bisa dicari dan diketuk untuk dibuka.
- Alur izin ikon melayang diperbaiki: setelah pengguna kembali dari halaman izin Android, status switch mengikuti izin aktual dan service ikon langsung dinyalakan jika izin diberikan.
- CI menjalankan tes unit dan smoke test Android emulator, lalu mengunggah APK debug sebagai artifact `identity-shield-debug`.

### Sebelum rilis ke pengguna umum
- APK dari workflow adalah **debug APK**, bukan APK rilis Play Store. Untuk publikasi, buat varian `release`, kelola keystore/signing key secara privat, dan jangan commit keystore atau password ke repository.
- Provider lokasi memakai foreground service `specialUse` pada Android 14+; deklarasi dan subtype-nya tetap memerlukan evaluasi kebijakan Google Play sebelum distribusi. Fitur ini belum diuji pada perangkat nyata dan tidak boleh dipasarkan sebagai lokasi GPS fisik atau hasil yang dijamin untuk semua aplikasi.
- Lengkapi kebijakan privasi yang dapat diakses publik, kontak dukungan, serta deklarasi Data safety Google Play yang sesuai dengan layanan pihak ketiga yang dihubungi (misalnya `api.ipify.org` saat pengguna menekan tombol cek IP).
- Uji di perangkat nyata: versi Android minimum/target, izin overlay dan perilakunya saat aplikasi ditutup, tautan masuk/Bagikan, proxy gagal/putus, orientasi dan ukuran layar, serta penghapusan sesi WebView.
- Pemilihan Identity Shield sebagai Home mengubah layar beranda pilihan pengguna. Pastikan pengguna tahu cara kembali ke launcher bawaan melalui Pengaturan Android > Aplikasi default > Aplikasi Home.
- Proyek ini belum menyediakan VPN sistem. Jangan memasarkan profil browser atau proxy WebView sebagai anonimitas penuh atau proteksi untuk aplikasi Android lain.

**Build lokal:** dari folder proyek jalankan `gradle testDebugUnitTest` lalu `gradle assembleDebug` (atau gunakan Android Studio > Build > Build APK). APK debug umumnya berada di `app/build/outputs/apk/debug/app-debug.apk`. Workflow CI berjalan pada push ke `main`/`develop`, pull request, atau workflow dispatch manual.

**Build rilis bertanda tangan:** workflow manual `Android Signed Release` membutuhkan GitHub Actions secrets `WRT_RELEASE_KEYSTORE_BASE64`, `WRT_RELEASE_STORE_PASSWORD`, `WRT_RELEASE_KEY_ALIAS`, dan `WRT_RELEASE_KEY_PASSWORD`. Buat key sendiri secara interaktif dengan `keytool -genkeypair -v -keystore wrt-release.jks -alias wrt-release -keyalg RSA -keysize 3072 -validity 10000`, simpan backup offline, lalu isi secret base64 dengan `base64 -w0 wrt-release.jks`. Jangan unggah file key ke percakapan/repositori atau commit ke Git; jangan kehilangan key karena pembaruan berikutnya harus ditandatangani dengan key yang sama. Build lokal menerima variabel lingkungan dengan nama yang sama (untuk file gunakan `WRT_RELEASE_STORE_FILE`). Tidak ada APK rilis yang ditandatangani sampai pemilik menyediakan dan memasang key tersebut.

**Batas privasi lintas aplikasi dan VPN:** WRT Droid belum mengubah Android ID, IMEI, atau identitas aplikasi lain, dan tidak mengisolasi aplikasi target. Hal itu tidak dapat dipaksakan oleh launcher Android biasa; Work Profile/Device Owner perlu provisioning resmi pada perangkat uji dan bukan spoof identitas sistem. Modul `VpnService` yang lama adalah placeholder, bukan tunnel aktif. Untuk membuat tunnel nyata diperlukan konfigurasi server/protokol (misalnya file WireGuard milik pengguna) dan persetujuan VPN Android; belum ada endpoint/server atau kredensial dalam proyek ini. Jangan mengaktifkan atau mengiklankan VPN sebelum engine tunnel nyata, routing/DNS/IPv6, kill/leak behavior, dan pemulihan jaringan diuji.

## Package

`com.frostbyte.identityshield`
