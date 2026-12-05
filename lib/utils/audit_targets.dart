/// URL uji privasi / leak (dibuka dengan profil aktif).
class AuditTargets {
  static const items = <AuditItem>[
    AuditItem(
      title: 'BrowserLeaks — IP & WebRTC',
      url: 'https://browserleaks.com/ip',
      description: 'Cek IP publik & indikasi WebRTC',
    ),
    AuditItem(
      title: 'BrowserLeaks — Canvas',
      url: 'https://browserleaks.com/canvas',
      description: 'Uji canvas fingerprint',
    ),
    AuditItem(
      title: 'BrowserLeaks — WebRTC',
      url: 'https://browserleaks.com/webrtc',
      description: 'Detail WebRTC leak',
    ),
    AuditItem(
      title: 'AmIUnique',
      url: 'https://amiunique.org/fingerprint',
      description: 'Skor unik fingerprint browser',
    ),
    AuditItem(
      title: 'Cover Your Tracks (EFF)',
      url: 'https://coveryourtracks.eff.org/',
      description: 'Tes pelacakan & fingerprint',
    ),
    AuditItem(
      title: 'DNS leak test',
      url: 'https://dnsleaktest.com/',
      description: 'Cek DNS resolver yang terlihat',
    ),
  ];
}

class AuditItem {
  final String title;
  final String url;
  final String description;
  const AuditItem({
    required this.title,
    required this.url,
    required this.description,
  });
}
