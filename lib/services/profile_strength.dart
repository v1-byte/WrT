import '../models/device_profile.dart';
import 'ip_guard.dart' show isPublicIp;

enum StrengthLevel { ok, warn }

class StrengthCheck {
  final String title;
  final StrengthLevel level;
  final String detail;

  const StrengthCheck(this.title, this.level, this.detail);
}

class ProfileStrength {
  final List<StrengthCheck> checks;

  const ProfileStrength(this.checks);

  int get total => checks.length;
  int get okCount => checks.where((c) => c.level == StrengthLevel.ok).length;
  bool get allOk => okCount == total;
}

/// Memeriksa seberapa kuat dan konsisten Setting profil, dan menjelaskan
/// setiap kekurangan dengan langkah perbaikannya. Murni (tanpa platform
/// channel) supaya bisa dites.
ProfileStrength assessProfile({
  required DeviceProfile profile,
  required bool ipGuardOn,
  required bool proxyActive,
  required bool autoApply,
}) {
  if (!profile.isComplete) {
    return const ProfileStrength([
      StrengthCheck(
        'Profil lengkap',
        StrengthLevel.warn,
        'Isi nama, IP, lokasi, dan email perangkat, lalu simpan.',
      ),
    ]);
  }

  final checks = <StrengthCheck>[];

  // 1) Model dikenal -> UA, layar, core, dan RAM saling cocok.
  final spec = profile.spec;
  checks.add(spec != null
      ? StrengthCheck(
          'Model perangkat',
          StrengthLevel.ok,
          '${spec.name} dikenal: User-Agent memakai ${spec.uaModel}, '
              '${spec.summary}.',
        )
      : StrengthCheck(
          'Model perangkat',
          StrengthLevel.warn,
          '"${profile.name}" tidak ada di katalog, jadi layar, core, dan RAM '
              'memakai nilai profil identitas dan bisa tidak cocok dengan '
              'model ini. Pilih nama dari daftar atau sesuaikan nilainya di '
              'profil identitas.',
        ));

  // 2) Lokasi punya koordinat -> situs dan GPS sistem bisa menerimanya.
  checks.add(profile.hasCoords
      ? const StrengthCheck(
          'Lokasi',
          StrengthLevel.ok,
          'Koordinat ditemukan. Zona waktu dan bahasa WRT Web mengikuti titik '
              'ini.',
        )
      : const StrengthCheck(
          'Lokasi',
          StrengthLevel.warn,
          'Koordinat belum ditemukan, jadi situs dan GPS sistem belum menerima '
              'lokasi. Ubah profil dan isi nama yang lebih lengkap atau '
              '"lat, lng".',
        ));

  // 3) IP: hanya proxy yang mengubah IP; IP publik jadi kunci bila Penjaga IP nyala.
  if (proxyActive) {
    checks.add(const StrengthCheck(
      'IP',
      StrengthLevel.ok,
      'Proxy profil aktif: WRT Web memakai IP proxy.',
    ));
  } else if (isPublicIp(profile.ip) && ipGuardOn) {
    checks.add(StrengthCheck(
      'IP',
      StrengthLevel.ok,
      'Kunci IP aktif: halaman hanya dimuat bila IP keluar sama dengan '
          '${profile.ip}.',
    ));
  } else if (isPublicIp(profile.ip)) {
    checks.add(const StrengthCheck(
      'IP',
      StrengthLevel.warn,
      'IP publik sudah diisi tetapi Penjaga IP mati, jadi kunci tidak '
          'berlaku. Nyalakan Penjaga IP di Pengaturan.',
    ));
  } else {
    checks.add(const StrengthCheck(
      'IP',
      StrengthLevel.warn,
      'IP bukan IP publik dan tidak ada proxy, jadi situs melihat IP jaringan '
          'asli. Pasang proxy, atau isi IP publik dan nyalakan Penjaga IP.',
    ));
  }

  // 4) WRT Droid: lokasi tiruan sudah aktif sebelum aplikasi dibuka.
  checks.add(autoApply
      ? const StrengthCheck(
          'WRT Droid',
          StrengthLevel.ok,
          'Profil diterapkan otomatis sebelum aplikasi dibuka. Bila lokasi '
              'tiruan belum aktif, WRT bertanya dulu sebelum membuka.',
        )
      : const StrengthCheck(
          'WRT Droid',
          StrengthLevel.warn,
          'Belum otomatis: lokasi tiruan hanya aktif bila Anda menekan '
              '"Terapkan" lebih dulu. Nyalakan penerapan otomatis agar tidak '
              'terlewat.',
        ));

  return ProfileStrength(checks);
}
