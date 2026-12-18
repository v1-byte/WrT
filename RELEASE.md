# Badge W Engine: tampilan lebih profesional

- Bingkai pelangi yang berputar dan teks merek bergradasi dihapus. Kini latar gelap pekat dengan garis tepi tipis netral; satu-satunya aksen merek adalah huruf "W" oranye.
- Warna hanya untuk makna: hijau = sinyal baik, kuning = sedang, merah = lemah, abu-abu = offline (sebelumnya "baik" berwarna cyan). Nilai dBm memakai warna status, jenis sambungan putih.
- Unduh dan unggah tampil bersama ("↓ 19 KB/s  ↑ 2 KB/s"). Angka memakai lebar tetap (tabular) supaya tidak bergoyang.
- Hemat baterai: tidak ada lagi animasi tanpa henti tiap frame. Batang sinyal hanya bergerak halus saat levelnya berubah, lalu berhenti; selebihnya gambar ulang hanya tiap detik saat data diperbarui.
- Tinggi 42 → 40 dp. API publik (`Snapshot`, `update`, `fmtRate`) tidak berubah, jadi `OverlayService` dan `SignalSampler` tidak perlu diubah. Deskripsi aksesibilitas kini menyebut unggah.
- Belum dikompilasi dan belum dilihat di HP. Berkas lama disimpan di luar zip sebagai pembanding. Uji: badge tampil di atas layar utama dan di dalam aplikasi lain, warna berubah saat sinyal turun, mode offline menampilkan "OFFLINE" dan tanda "—", nama perangkat panjang terpotong dengan "…", dan huruf diperbesar di Pengaturan Android tidak merusak tata letak.

# Agen AICC: privasi teks layar (poin 9)

- Teks layar yang dikirim ke penyedia AI kini disaring dulu oleh `ScreenRedactor` (murni, tanpa Android). Disamarkan: OTP/PIN/CVV/kode verifikasi (termasuk bila kata "Kode OTP" dan angkanya tampil di elemen terpisah), nomor kartu (hanya yang lolos Luhn), nomor rekening dan IBAN (cek mod 97), token JWT/Bearer, kunci API vendor, kode pemulihan, string acak panjang mirip token, dan parameter rahasia di URL (`access_token`, `code`, `sig`, dst.). Label tombol dan teks biasa tidak diubah, nomor elemen `[n]` tetap, jadi agen tetap bisa bekerja.
- Dipasang di satu tempat, `WrtAccessibilityService`: jalur agen (`walkAgent`, `captureAgentScreen`) dan jalur baca layar panel chat (`collect`, `capture`), termasuk judul jendela dan alamat halaman. Label yang ditampilkan ke pengguna ikut disaring.
- Sudah ada sebelumnya dan tidak berubah: kolom kata sandi dilewati, isi kolom isian tidak dibaca, tangkapan layar tidak dikirim bila ada kolom sandi.
- Batasan jujur: penyaring berbasis pola, jadi rahasia dengan bentuk tak lazim bisa lolos, dan angka biasa yang kebetulan mirip bisa ikut tersamar. Teks yang kamu ketik sendiri di chat tidak disaring. Agen Flutter (`WebAgentRunner`) tidak diubah.
- Tes: `ScreenRedactorTest` (10 kasus). Belum dikompilasi (sandbox tanpa Kotlin/Android SDK); pola regex hanya diperiksa ulang lewat Python. Jalankan `./gradlew testDebugUnitTest`. Di perangkat: buka layar yang menampilkan kode OTP atau kartu, beri tugas apa saja, lalu cek Log: teks sensitif harus tampil sebagai "[OTP disamarkan]" / "[kartu disamarkan]".

# Agen AICC: memori (poin 8) dan ketahanan layanan Aksesibilitas (poin 10)

Memori
- Obrolan Kopilot dan AICC kini tersimpan di perangkat (terenkripsi AES-GCM, kunci Android Keystore) dan dilupakan setelah 14 hari tidak aktif. Sebelumnya hanya di memori dan hilang saat aplikasi ditutup.
- Jendela riwayat ke model dibatasi anggaran karakter (12.000), bukan 12 pesan. Giliran lama yang tidak muat diringkas lokal menjadi daftar pertanyaan, tanpa panggilan model tambahan.
- Agen menyimpan satu catatan ringkas per tugas (tugas, status, hasil akhir, jumlah langkah). Catatan yang mirip dengan tugas baru, ditambah tugas terbaru (kurang dari 24 jam), disisipkan ke prompt sebagai petunjuk, bukan perintah. Isi layar dan log langkah tidak disimpan.
- Semua teks disamarkan sebelum disimpan (kunci API, JWT, Bearer, nomor kartu lolos Luhn, OTP/PIN/CVV). Saklar "Ingatan" di menu AI (nyala secara bawaan); mematikannya menghapus semuanya. Tombol "Lupakan" menghapus kapan saja.

Ketahanan
- Layanan terputus di tengah tugas: agen menunggu sampai 15 dtk agar tersambung kembali. Bila WRITE_SECURE_SETTINGS sudah diberikan lewat adb, agen mencoba mematikan lalu menyalakan lagi entri WRT sendiri (maks 2x per tugas, jeda 60 dtk). Bila tetap gagal, agen berhenti dengan pesan yang membedakan "belum aktif" dari "terdaftar tetapi terputus".
- Tugas yang terhenti karena layanan terputus, sambungan AI gagal, atau proses dimatikan sistem disimpan sebagai titik pulih (30 menit). Panel AICC menawarkan "Lanjutkan"; melanjutkan tetap lewat rencana dan izin seperti tugas baru, persetujuan lama tidak diwariskan.
- Layar tetap menyala selama agen bekerja (tombol Stop yang melayang menahan layar), supaya batas waktu layar tidak memutus tugas.
- Baris izin baru "Tanpa pembatasan baterai" di menu AI, dan chip konteks membedakan layanan yang terputus dari yang belum aktif.
- Belum diterapkan di agen Flutter (WebAgentRunner). Catatan: belum dikompilasi; jalankan `./gradlew testDebugUnitTest` dan `flutter test`.

# WRT 1.30.0 (build 54): migrasi pengaturan terpusat

- Setting profil (nama HP, IP, lokasi, email, software, proxy, DNS publik) hanya diisi di satu tempat: Pengaturan → Setting profil. Tidak ada lagi tombol "Terapkan" terpisah di WRT Web atau WRT Droid.
- Setiap kali disimpan, pengaturan langsung diterapkan ke WRT Web dan GPS sistem (WRT Droid dan aplikasi lain), lalu jaringan (proxy/DNS). Hasilnya ditampilkan jujur: apa yang berlaku dan apa yang belum.
- Pengaturan jadi hub: Bantuan dan Semua fitur dipindah dari bilah atas ke Pengaturan.
- Bilah atas hanya menyisakan tombol Pengaturan. Tombol AI melayang tetap ada di WRT Web dan WRT Droid.
- WRT Web tidak lagi menampilkan kartu profil, proxy, dan status perlindungan; cukup satu baris ringkas profil aktif.
- WRT Droid tidak lagi menampilkan ringkasan profil, tombol terapkan, tombol panel status, lokasi tiruan, dan kopilot di baris judul.
- Kartu profil ringkas (merk/nama HP, IP, lokasi, software, proxy, DNS) tampil di bawah kolom pencarian WRT Web, dan di bawah animasi WRT Droid tepat di atas daftar APK. Ketuk kartu untuk membuka Setting profil.
- Kopilot AI jadi panel tetap di bawah layar utama (WRT Web dan WRT Droid). Tetap terbuka saat pindah tab. Ciutkan lewat tombol di header panel; tombol AI melayang membuka lagi. Aksi agen tetap butuh persetujuan per langkah.
- Catatan: belum dikompilasi di perangkat. Jalankan `flutter analyze` dan `flutter test`.

# WRT 1.29.2 (build 53)

- Pengaturan jaringan mempertahankan input proxy manual dan menambahkan pilihan otomatis berdasarkan lokasi WRT yang sedang efektif (lokasi aktif, profil perangkat, atau skenario).
- Pemilihan otomatis hanya memakai proxy tersimpan yang aktif, dites sehat dalam 24 jam terakhir, dan IP keluarnya memiliki negara yang cocok dengan negara lokasi. Jika beberapa proxy cocok, yang latensinya terbaik dipilih.
- Pada mode VPN, pemilih otomatis hanya menawarkan proxy SOCKS5 yang dapat menjalankan full tunnel. Pemilihan menyiapkan konfigurasi; koneksi baru berubah setelah pengguna menekan “Terapkan”.
- Pengaturan IP manual pada profil perangkat tetap tersedia. Pencocokan lokasi dibatasi pada negara—bukan jaminan kota atau IP publik arbitrer.
- Kopilot WRT Droid dapat membaca daftar aplikasi yang sedang tampil, mencari aplikasi, memuat ulang daftar, dan mengubah favorit.
- Kopilot dapat membuka APK dari daftar tersebut hanya setelah persetujuan pengguna, termasuk saat mode otomatis aktif. Agen tidak dapat mengubah pengaturan/izin Android, profil lokasi/proxy, atau memasang maupun menghapus APK.

## Build dan penandatanganan

Workflow rilis menjalankan `flutter analyze`, `flutter test`, lalu `flutter build apk --release`. Kegagalan tes dilaporkan tetapi tidak menghalangi build APK; APK hanya dilampirkan bila build release berhasil. APK disusun untuk ARMv7 dan ARM64.

Bila `android/key.properties` tidak tersedia, konfigurasi Gradle proyek memakai debug keystore. APK tersebut cocok untuk sideload dan pengujian, tetapi bukan untuk publikasi Play Store atau pembaruan aplikasi yang memerlukan signing key milik penerbit. Untuk distribusi produksi, konfigurasi keystore sendiri.

## Agen AICC: balasan terstruktur + Mode Visual
- Balasan model agen kini lewat tool-calling (`act`), lalu JSON mode, lalu teks bebas; fitur yang ditolak provider
  diturunkan otomatis. Semua jalur divalidasi di `AgentReply` (alias aksi, angka bertipe teks, kolom wajib).
  Jawaban tak valid dikembalikan ke model beserta alasannya.
- Mode Visual (opt-in, mati bawaan; panel AICC → Keamanan): tangkapan layar dilampirkan untuk game/canvas/WebView/tombol
  tanpa label; aksi baru `look` dan `tap_xy` (grid 0..1000, selalu minta izin). Tidak dikirim bila ada kolom kata sandi
  atau layar terlindungi; maks 25 per tugas. Butuh Android 11+ dan menyalakan ulang layanan Aksesibilitas sekali
  (flag `canTakeScreenshot` baru).
- Belum disentuh: agen Flutter `WebAgentRunner` masih memakai parser teks lama (`parseAgentAction`).

## Agen AICC: model tidak dipatok + jaringan tahan gangguan
- Model mati (404): `AiHttp` mengambil `GET /models` provider, memilih pengganti menurut KELUARGA nama dan versi stabil
  tertinggi (`ModelResolver`), menyimpannya, lalu mengulang. Tidak ada daftar ID mati tulisan tangan yang perlu dirawat.
  ID bawaan (`gemini-3.8-flash`, `z-ai/glm-5.3-flash`, dst.) kini hanya titik awal.
- `AiHttp` dipakai agen, perencana, dan panel chat: tunggu jaringan (maks 12 dtk), retry 429/5xx/408/putus dengan jeda
  eksponensial + acak dan menghormati `Retry-After`, lalu beralih ke provider cadangan bila kunci ditolak (401/403),
  saldo habis (402), atau gangguan berlanjut. Pesan peralihan tampil di panel.
- Provider cadangan = provider lain yang kuncinya SUDAH tersimpan di Pengaturan Kopilot (otomatis, tanpa kolom baru).
  Hapus kunci provider itu bila tidak ingin data layar dikirim ke sana. Worker Cloudflare tidak dipakai sebagai cadangan.
- Agen kini streaming (SSE): batas diam 45 dtk per potongan (75 dtk dengan gambar), batas total 120 dtk; balasan JSON
  biasa tetap terbaca. Argumen tool-call disusun dari potongan (`SseAccumulator`).
- Belum disentuh: agen Flutter `WebAgentRunner` dan `copilot_service.dart` (jalur Dart) masih memakai retry lama.
