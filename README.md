# WRT — Wireless Rooted Tool (Flutter) v1.9.1

by **frostbyte. Tech**

Satu APK, dua fitur di bilah bawah:
- **WRT Web**: tempel URL → Cari/Jalankan → profil + fingerprint di WebView
- **WRT Droid**: kolom APK → jalankan → Overlay / Lokasi custom

## Baru di v1.9.1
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
