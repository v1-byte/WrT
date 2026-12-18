
import 'package:flutter/material.dart';

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Privasi & batasan')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Tentang WRT', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            'WRT adalah aplikasi Android dengan dua mode:\n'
            '• WRT Web — membuka URL di WebView milik WRT dengan profil identitas.\n'
            '• WRT Droid — menampilkan APK terinstal dan membukanya, plus overlay/mock location opsional.',
          ),
          const SizedBox(height: 20),
          Text('Data di perangkat', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            'Profil, riwayat URL, favorit, dan preferensi (tema, dll.) disimpan lokal di perangkat. '
            'WRT tidak mengirim data tersebut ke server pengembang. '
            'Hapus data aplikasi dari pengaturan Android untuk menghapus semuanya.',
          ),
          const SizedBox(height: 20),
          Text('Kopilot AI (opsional)', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            'Jika diaktifkan dan API key diisi, pesan yang Anda ketik di Kopilot dikirim ke '
            'provider yang Anda pilih (OpenAI GPT, Groq, Google Gemini, NVIDIA NIM, atau Worker yang dikonfigurasi). Riwayat obrolan hanya di memori. '
            'API key disimpan terenkripsi di perangkat. Matikan tombol Kopilot di Pengaturan '
            'untuk menyembunyikannya. Permintaan dari overlay Android memakai koneksi perangkat langsung, bukan proxy WRT Web. '
            'Worker pihak ketiga dapat memproses data sesuai kebijakan pengelolanya. Jangan gunakan API key yang pernah dibagikan secara publik.',
          ),
          const SizedBox(height: 20),
          Text('Diagnosa jaringan', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            'Tab Diagnosa jaringan di panel Kopilot (tidak butuh API key) menghubungi '
            'gstatic.com, cloudflare.com, host provider AI yang dipilih, dan api.ipify.org (cadangan) '
            'untuk mengukur latensi dan IP publik. Koneksinya langsung dari app, bukan '
            'lewat proxy WebView. Bila profil memakai proxy, diagnosa juga membuka '
            'cloudflare.com lewat WebView (memakai proxy itu) untuk membandingkan IP, '
            'dan menyambung TCP langsung ke alamat proxy untuk mengujinya. '
            'Hasil dan log galat WebView hanya di memori. '
            '"Tanya Kopilot" mengirim ringkasan hasil ke provider yang dipilih dengan IP disamarkan, '
            'tanpa URL dan tanpa alamat proxy.',
          ),
          const SizedBox(height: 20),
          Text('Rekam halaman', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            'Tombol rekam di WRT Web hanya aktif bila Anda menekannya. Ia mencatat '
            'permintaan fetch/XHR (URL tanpa query, status, dan isi bila JSON) lalu '
            'menyimpan HTML dan CSS halaman ke berkas ZIP di folder app. Cookie, '
            'header, dan isian formulir tidak direkam. Berkas hanya keluar dari '
            'perangkat bila Anda memilih membagikannya. Bila opsi unduh aset dipilih, app '
            'mengunduh gambar, CSS, font, dan JS halaman (juga menyimpan skrip inline) langsung dari app (bukan '
            'WebView), lewat proxy HTTP profil bila ada, tanpa cookie. Jenis proxy '
            'lain membuat unduhan dilewati agar IP tidak bocor, dan alamat jaringan '
            'lokal diblokir. HTML dan JSON bisa memuat '
            'data pribadi dari halaman itu, jadi periksa sebelum membagikan.',
          ),
          const SizedBox(height: 20),
          Text('Yang tidak dilakukan', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            '• Bukan VPN dan tidak mengenkripsi trafik seluruh perangkat\n'
            '• Tidak mengubah Android ID, IMEI, atau identitas APK lain\n'
            '• Mock location memakai test provider Android (dapat ditandai isMock)\n'
            '• Tidak menjamin anonimitas terhadap situs, ISP, atau pihak ketiga',
          ),
          const SizedBox(height: 20),
          Text('Izin yang diminta', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            '• Internet — memuat halaman di WRT Web\n'
            '• Daftar paket — menampilkan APK di WRT Droid\n'
            '• Overlay — badge W Engine dan tombol AI mengambang\n'
            '• Lokasi / mock — hanya jika Anda mengaktifkan lokasi tiruan\n'
            '• Notifikasi — status layanan mock location',
          ),
          const SizedBox(height: 20),
          Text('Tanggung jawab', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            'Gunakan hanya untuk pengujian privasi dan keperluan yang sah di wilayah Anda. '
            'Pengguna bertanggung jawab penuh atas cara memakai aplikasi ini.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
