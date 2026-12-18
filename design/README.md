# Aset desain asli

File di sini adalah aslinya, tidak ikut masuk ke APK:

- `original/copilot-icon.gif`: ikon Kopilot (kepala robot, 16 frame). Dikompres menjadi
  `android/app/src/main/res/drawable-nodpi/aicc_copilot_sheet.webp` (sprite 4x4, 512x480).
- `original/aicc-logo.png`: logo AiC-C. Dikompres menjadi `aicc_logo.webp` (420 px).

Dipakai di: ikon dock (DockIconView, AiccIconView), puncak panel Kopilot dan AICC (BrandViews.kt),
avatar jawaban Kopilot, serta layar PIN dan menu pengaturan AICC.
- `original/w-enggine-logo.png`: logo W-Enggine ("W" oranye, "Enggine" hitam). Dikompres menjadi
  `android/app/src/main/res/drawable-nodpi/w_engine_logo.webp` (500 px, 19,6 KB, "Enggine" dan garis bawah dibuat putih
  sebagai bahan dasar). Dipakai di kapsul W ENGINE (WEngineView), tertutup maupun kepala kolom terbuka, di SEMUA tema:
  saat dipakai, warnanya diganti mengikuti palet tema (`LogoTint`: putih → warna teks tema, oranye → oranye tema),
  jadi file ini tidak perlu dibuat per tema.
- `w_engine_mark.webp` (192 px, siluet oranye datar): lambang "W" saja, dipotong dari logo di atas (komponen oranye paling
  kiri; "Enggine" dan garis di atasnya dibuang). Dipakai di kotak kecil W Engine di tepi kanan layar (`EdgeDock`,
  `WEngineView.markFor`), juga diwarnai mengikuti palet tema lewat `LogoTint`.
