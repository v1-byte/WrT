/// Katalog DNS publik (saran) untuk Setting jaringan. Alamat adalah milik
/// penyedia masing-masing dan tidak diuji langsung dari aplikasi ini.
class DnsPreset {
  final String id;
  final String name;
  final String note;
  final String primary;
  final String secondary;

  /// Nama host DNS-over-TLS untuk "Private DNS" Android (mode tanpa VPN);
  /// null bila penyedia tidak menyediakannya.
  final String? privateDnsHost;

  const DnsPreset({
    required this.id,
    required this.name,
    required this.note,
    required this.primary,
    required this.secondary,
    this.privateDnsHost,
  });
}

const List<DnsPreset> kDnsPresets = [
  DnsPreset(
    id: 'cloudflare',
    name: 'Cloudflare',
    note: 'Cepat, tanpa penyaringan.',
    primary: '1.1.1.1',
    secondary: '1.0.0.1',
    privateDnsHost: 'one.one.one.one',
  ),
  DnsPreset(
    id: 'google',
    name: 'Google',
    note: 'Umum dan stabil.',
    primary: '8.8.8.8',
    secondary: '8.8.4.4',
    privateDnsHost: 'dns.google',
  ),
  DnsPreset(
    id: 'quad9',
    name: 'Quad9',
    note: 'Memblokir domain berbahaya.',
    primary: '9.9.9.9',
    secondary: '149.112.112.112',
    privateDnsHost: 'dns.quad9.net',
  ),
  DnsPreset(
    id: 'adguard',
    name: 'AdGuard',
    note: 'Memblokir iklan dan pelacak.',
    primary: '94.140.14.14',
    secondary: '94.140.15.15',
    privateDnsHost: 'dns.adguard-dns.com',
  ),
  DnsPreset(
    id: 'opendns',
    name: 'OpenDNS',
    note: 'Penyaringan dasar oleh Cisco.',
    primary: '208.67.222.222',
    secondary: '208.67.220.220',
  ),
  DnsPreset(
    id: 'cleanbrowsing',
    name: 'CleanBrowsing (keamanan)',
    note: 'Memblokir situs berbahaya dan phishing.',
    primary: '185.228.168.9',
    secondary: '185.228.169.9',
    privateDnsHost: 'security-filter-dns.cleanbrowsing.org',
  ),
];

/// Id khusus untuk DNS yang diketik sendiri.
const String kDnsCustomId = 'custom';

DnsPreset? dnsPresetById(String id) {
  for (final p in kDnsPresets) {
    if (p.id == id) return p;
  }
  return null;
}

final RegExp _ipv4Re = RegExp(
    r'^(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(\.(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3}$');

bool isValidIpv4(String s) => _ipv4Re.hasMatch(s.trim());

/// Pesan galat untuk satu alamat DNS; null bila boleh dipakai.
/// [required] = kolom wajib diisi (DNS utama).
String? dnsAddressError(String raw, {bool required = false}) {
  final t = raw.trim();
  if (t.isEmpty) return required ? 'DNS utama wajib diisi' : null;
  if (!isValidIpv4(t)) return 'Harus alamat IPv4, contoh 1.1.1.1';
  if (t == '0.0.0.0' ||
      t == '255.255.255.255' ||
      t.startsWith('127.') ||
      t == '10.77.0.1' ||
      t == '10.77.0.2') {
    return 'Alamat ini tidak bisa dipakai sebagai DNS';
  }
  return null;
}
