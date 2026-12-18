/// Ceklis kesiapan awal: hal-hal yang harus beres supaya mock GPS tidak
/// dimatikan sistem. Logika murni; status dibaca di layar dari native.

enum ReadinessId { devOptions, mockApp, notifications, battery, locationPermission, overlay, webViewProxy }

class ReadinessInputs {
  final bool devOptions;
  final bool mockAppSelected;
  final bool notifications;
  final bool batteryExempt;
  final bool locationPermission;
  final bool overlay;
  final bool webViewProxy;
  final int sdk;

  const ReadinessInputs({
    this.devOptions = false,
    this.mockAppSelected = false,
    this.notifications = false,
    this.batteryExempt = false,
    this.locationPermission = false,
    this.overlay = false,
    this.webViewProxy = false,
    this.sdk = 0,
  });

  /// Dari balasan native `readinessStatus` (+ izin lokasi dari geolocator).
  factory ReadinessInputs.fromNative(Map<String, dynamic> m, {bool locationPermission = false}) =>
      ReadinessInputs(
        devOptions: m['devOptions'] == true,
        mockAppSelected: m['appSelected'] == true,
        notifications: m['notifications'] == true,
        batteryExempt: m['batteryExempt'] == true,
        overlay: m['overlay'] == true,
        webViewProxy: m['proxySupported'] == true,
        locationPermission: locationPermission,
        sdk: (m['sdk'] as num?)?.toInt() ?? 0,
      );
}

class ReadinessItem {
  final ReadinessId id;
  final String title;
  final String why;
  final bool done;

  /// Wajib supaya mock GPS berjalan stabil. false = opsional.
  final bool required;
  final String actionLabel;

  const ReadinessItem({
    required this.id,
    required this.title,
    required this.why,
    required this.done,
    required this.required,
    required this.actionLabel,
  });
}

List<ReadinessItem> buildReadiness(ReadinessInputs i) => [
      ReadinessItem(
        id: ReadinessId.devOptions,
        title: 'Nyalakan Opsi pengembang',
        why: 'Android hanya mengizinkan lokasi tiruan bila Opsi pengembang '
            'menyala (ketuk "Nomor versi" 7 kali di Tentang ponsel).',
        done: i.devOptions,
        required: true,
        actionLabel: 'Buka pengaturan',
      ),
      ReadinessItem(
        id: ReadinessId.mockApp,
        title: 'Pilih WRT sebagai aplikasi lokasi tiruan',
        why: 'Di Opsi pengembang, cari "Pilih aplikasi lokasi palsu", lalu pilih WRT.',
        done: i.mockAppSelected,
        required: true,
        actionLabel: 'Buka pengaturan',
      ),
      ReadinessItem(
        id: ReadinessId.notifications,
        title: 'Izinkan notifikasi',
        why: 'Mock GPS berjalan sebagai layanan latar depan; notifikasinya '
            'memuat tombol Stop. ${i.sdk >= 33 ? 'Android 13+ meminta izin ini.' : ''}'
            .trim(),
        done: i.notifications,
        required: true,
        actionLabel: 'Izinkan notifikasi',
      ),
      ReadinessItem(
        id: ReadinessId.battery,
        title: 'Jangan hemat baterai untuk WRT',
        why: 'Tanpa ini sebagian ponsel mematikan layanan mock GPS saat layar '
            'padam atau aplikasi di latar belakang.',
        done: i.batteryExempt,
        required: true,
        actionLabel: 'Izinkan',
      ),
      ReadinessItem(
        id: ReadinessId.locationPermission,
        title: 'Izin lokasi (opsional)',
        why: 'Hanya untuk tombol "Lokasi saya" di peta. Mock GPS tidak '
            'membutuhkannya.',
        done: i.locationPermission,
        required: false,
        actionLabel: 'Izinkan',
      ),
      ReadinessItem(
        id: ReadinessId.overlay,
        title: 'Izin tampil di atas aplikasi (opsional)',
        why: 'Untuk badge W Engine dan tombol AI mengambang.',
        done: i.overlay,
        required: false,
        actionLabel: 'Izinkan',
      ),
      ReadinessItem(
        id: ReadinessId.webViewProxy,
        title: 'WebView mendukung proxy (opsional)',
        why: 'Dibutuhkan agar proxy profil berlaku. Perbarui Android System '
            'WebView bila belum.',
        done: i.webViewProxy,
        required: false,
        actionLabel: 'Lihat petunjuk',
      ),
    ];

/// Semua butir wajib beres.
bool readinessReady(List<ReadinessItem> items) =>
    items.where((e) => e.required).every((e) => e.done);

int readinessMissingRequired(List<ReadinessItem> items) =>
    items.where((e) => e.required && !e.done).length;
