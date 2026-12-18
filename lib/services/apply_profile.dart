import '../models/device_profile.dart';
import 'ip_guard.dart' show isPublicIp, locationVsExitWarning;
import 'network_diagnostics.dart' show IpResult, sameIp;

/// Judul butir laporan untuk IP yang dilihat aplikasi native (jaringan ponsel).
/// Dipakai juga oleh WRT Droid untuk memutuskan perlu bertanya.
const kDeviceExitTarget = 'Jaringan ponsel (aplikasi lain)';

/// Judul butir laporan untuk VPN penuh yang menyamakan IP aplikasi lain
/// dengan IP kunci.
const kDeviceVpnTarget = 'VPN jaringan ponsel';

/// Butir laporan untuk IP jaringan ponsel (tanpa proxy) yang dilihat aplikasi
/// lain: sesuai atau tidak dengan IP kunci dan lokasi tiruan. Null bila IP
/// belum diukur. Murni supaya bisa dites.
ApplyItem? deviceExitItem({required DeviceProfile profile, IpResult? exit}) {
  if (exit == null) return null;
  const t = kDeviceExitTarget;
  if (!exit.ok) {
    return ApplyItem(
      t,
      ApplyStatus.info,
      'IP jaringan ponsel tidak bisa diukur (${exit.error ?? 'offline'}). '
          'Pemeriksaan IP dan lokasi untuk aplikasi lain dilewati.',
    );
  }
  final ip = exit.ip!;
  final country = exit.country;
  final where = country == null ? '' : ' ($country)';
  if (isPublicIp(profile.ip) && !sameIp(ip, profile.ip)) {
    return ApplyItem(
      t,
      ApplyStatus.needsAction,
      'IP jaringan ponsel $ip$where berbeda dari IP kunci ${profile.ip.trim()}. '
          'Aplikasi lain memakai IP ini. Untuk mengubahnya, WRT butuh VPN penuh '
          'dengan proxy SOCKS5 yang keluarnya IP kunci.',
    );
  }
  if (profile.hasCoords) {
    final warn = locationVsExitWarning(profile.lat!, profile.lng!, country);
    if (warn != null) {
      return ApplyItem(
        t,
        ApplyStatus.needsAction,
        'IP jaringan ponsel $ip$where tidak cocok dengan lokasi tiruan. $warn '
            'Aplikasi lain melihat ketidakcocokan ini.',
      );
    }
  }
  return ApplyItem(
    t,
    ApplyStatus.info,
    'IP jaringan ponsel $ip$where. Pemeriksaan negara hanya tersedia untuk '
        'Indonesia; untuk lokasi lain, cocokkan sendiri.',
  );
}

/// Hasil menyalakan lokasi tiruan sistem saat profil diterapkan.
enum GpsOutcome {
  /// Lokasi tiruan aktif di GPS sistem.
  active,

  /// Perintah terkirim, tetapi WRT belum dipilih sebagai aplikasi lokasi
  /// tiruan di Opsi pengembang.
  notSelected,

  /// Perintah ke sistem gagal (lihat pesan galat).
  failed,

  /// Tidak dicoba: profil belum lengkap atau koordinat belum ditemukan.
  skipped,
}

enum ApplyStatus {
  /// Sudah berlaku.
  applied,

  /// Butuh tindakan pengguna agar berlaku.
  needsAction,

  /// Hanya keterangan (tidak ada yang perlu dilakukan).
  info,

  /// Tidak bisa dilakukan oleh aplikasi biasa; dijelaskan apa adanya.
  notPossible,
}

class ApplyItem {
  final String target;
  final ApplyStatus status;
  final String detail;

  const ApplyItem(this.target, this.status, this.detail);
}

class ApplyReport {
  final List<ApplyItem> items;

  /// Hasil lokasi tiruan sistem; WRT Droid memakainya untuk memutuskan boleh
  /// tidaknya membuka aplikasi tanpa bertanya.
  final GpsOutcome gps;

  const ApplyReport(this.items, {this.gps = GpsOutcome.skipped});

  bool get gpsActive => gps == GpsOutcome.active;

  bool get hasNeedsAction =>
      items.any((i) => i.status == ApplyStatus.needsAction);

  /// Satu kalimat ringkasan untuk snackbar.
  String get summary {
    final done = items.where((i) => i.status == ApplyStatus.applied).length;
    final todo = items.where((i) => i.status == ApplyStatus.needsAction).length;
    if (todo > 0) return '$done diterapkan, $todo butuh tindakan';
    return '$done diterapkan';
  }
}

/// Menyusun laporan jujur tentang apa yang berlaku setelah "Terapkan ke semua".
///
/// Murni (tanpa platform channel) supaya bisa dites. Efek samping (menyimpan
/// lokasi aktif, menyalakan lokasi tiruan) dilakukan [AppState] lebih dulu dan
/// hasilnya dilewatkan di sini.
ApplyReport buildApplyReport({
  required DeviceProfile profile,
  required GpsOutcome gps,
  String gpsError = '',
  required bool proxyActive,
  IpResult? deviceExit,
  /// Butir VPN penuh hasil penyamaan IP (null bila tidak ada yang dicoba).
  ApplyItem? vpnItem,
  /// True bila aplikasi lain keluar lewat VPN penuh (proxy SOCKS5).
  bool viaVpn = false,
}) {
  if (!profile.isComplete) {
    return const ApplyReport([
      ApplyItem(
        'Setting profil',
        ApplyStatus.needsAction,
        'Profil belum lengkap. Isi nama, IP, lokasi, dan email perangkat '
            'lebih dulu, lalu simpan.',
      ),
    ]);
  }

  final items = <ApplyItem>[];

  // 1) WRT Web: semua situs, termasuk app/situs berbasis web yang dibuka di sini.
  items.add(ApplyItem(
    'WRT Web dan situs/app berbasis web',
    ApplyStatus.applied,
    'Nama perangkat "${profile.name}" menjadi model di User-Agent'
        '${profile.hasCoords ? ', dan lokasi ${profile.lat!.toStringAsFixed(4)}, ${profile.lng!.toStringAsFixed(4)} diberikan ke geolokasi' : ''}. '
        'Berlaku di semua halaman yang dibuka lewat WRT Web.',
  ));

  if (!profile.hasCoords) {
    items.add(const ApplyItem(
      'Lokasi',
      ApplyStatus.needsAction,
      'Koordinat lokasi belum ditemukan (offline atau nama kurang jelas). '
          'Ubah profil, isi nama yang lebih lengkap atau "lat, lng".',
    ));
  }

  // 2) GPS sistem: satu-satunya jalur yang menjangkau aplikasi native lain.
  switch (gps) {
    case GpsOutcome.active:
      items.add(const ApplyItem(
        'WRT Droid dan aplikasi lain (GPS)',
        ApplyStatus.applied,
        'Lokasi tiruan aktif di GPS sistem, jadi aplikasi yang membaca GPS '
            'ponsel ikut melihat titik ini. Aplikasi yang mendeteksi lokasi '
            'tiruan, atau menebak lokasi dari IP/jaringan, tidak bisa dikelabui.',
      ));
    case GpsOutcome.notSelected:
      items.add(const ApplyItem(
        'WRT Droid dan aplikasi lain (GPS)',
        ApplyStatus.needsAction,
        'Belum berlaku: pilih WRT di Opsi pengembang → Pilih aplikasi lokasi '
            'tiruan, lalu tekan Terapkan lagi.',
      ));
    case GpsOutcome.failed:
      items.add(ApplyItem(
        'WRT Droid dan aplikasi lain (GPS)',
        ApplyStatus.needsAction,
        gpsError.isEmpty
            ? 'Lokasi tiruan gagal dinyalakan.'
            : 'Lokasi tiruan gagal dinyalakan: $gpsError',
      ));
    case GpsOutcome.skipped:
      if (profile.hasCoords) {
        items.add(const ApplyItem(
          'WRT Droid dan aplikasi lain (GPS)',
          ApplyStatus.needsAction,
          'Lokasi tiruan tidak dicoba.',
        ));
      }
  }

  // 3) IP: hanya proxy (termasuk VPN penuh yang memakai proxy) yang bisa
  // mengubahnya.
  if (viaVpn) {
    items.add(const ApplyItem(
      'IP',
      ApplyStatus.info,
      'VPN penuh aktif: aplikasi lain ikut keluar lewat proxy SOCKS5 itu, dan '
          'WRT Web memakai proxy yang sama.',
    ));
  } else if (proxyActive) {
    items.add(const ApplyItem(
      'IP',
      ApplyStatus.info,
      'Proxy profil aktif dipakai WRT Web, jadi situs melihat IP proxy. '
          'Aplikasi lain tetap memakai IP jaringan ponsel.',
    ));
  } else if (isPublicIp(profile.ip)) {
    items.add(ApplyItem(
      'IP',
      ApplyStatus.info,
      'IP ${profile.ip} dipakai sebagai kunci di WRT Web (butuh Penjaga IP '
          'aktif). IP itu sendiri tidak bisa diketik; hanya proxy yang '
          'mengubahnya.',
    ));
  } else {
    items.add(const ApplyItem(
      'IP',
      ApplyStatus.info,
      'IP tetap IP jaringan yang aktif. Untuk mengubahnya pasang proxy di '
          'profil identitas.',
    ));
  }

  // 3b) VPN penuh hasil penyamaan IP (bila ada), lalu IP yang benar-benar
  // dilihat aplikasi lain.
  if (vpnItem != null) items.add(vpnItem);
  final exitItem = deviceExitItem(profile: profile, exit: deviceExit);
  if (exitItem != null) items.add(exitItem);

  // 4) Hal yang tidak bisa dijangkau aplikasi biasa.
  items.add(const ApplyItem(
    'Nama/model HP dan email di aplikasi lain',
    ApplyStatus.notPossible,
    'Android tidak mengizinkan aplikasi biasa mengganti nama/model perangkat '
        'atau akun untuk aplikasi lain (butuh root atau Xposed). Nilai ini '
        'hanya terbaca di WRT Web; email hanya catatan.',
  ));
  items.add(const ApplyItem(
    'APK berbasis web (WebView sendiri)',
    ApplyStatus.notPossible,
    'APK HTML/hybrid yang jalan di WebView-nya sendiri tidak bisa disuntik '
        'WRT. Buka alamat situsnya di WRT Web agar profil ikut berlaku.',
  ));

  return ApplyReport(items, gps: gps);
}
