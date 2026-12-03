# WRT 1.7 — catatan rilis

## Fitur siap pakai
- WRT Web + WRT Droid (satu APK, navigasi bawah)
- Tema: Sistem / Terang / Gelap
- Profil identitas + fingerprint + WebRTC
- Overlay status (jaringan + centang sistem)
- Lokasi custom: cari tempat, tempel koordinat/tautan Maps, simpan lokasi, "Gunakan sebagai lokasi saya" (GPS sistem + WRT Web)
- Overlay
- Pengaturan lengkap: lokasi, overlay, cookie, desktop, export/import profil
- Onboarding + halaman privasi

## Sebelum unggah ke toko aplikasi
1. Ganti `applicationId` dan signing release (keystore sendiri).
2. Ikon launcher sudah tersedia; siapkan feature graphic.
3. Mock location / overlay / QUERY_ALL_PACKAGES sering ditolak kebijakan Play — siapkan justifikasi atau distribusi sideload.
4. Uji di perangkat nyata: izin overlay, mock location di Opsi pengembang, WebView, daftar APK.
5. Kebijakan privasi URL publik jika diminta toko.

## Build
```bash
flutter pub get
flutter build apk --release
# atau
flutter build appbundle --release
```
