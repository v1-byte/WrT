import 'package:flutter_test/flutter_test.dart';
import 'package:wrt_flutter/models/url_history.dart';
import 'package:wrt_flutter/utils/omnibox.dart';
import 'package:wrt_flutter/utils/url_policy.dart';

UrlHistoryEntry h(String url, {String? title, String? profile, bool fav = false}) => UrlHistoryEntry(
      id: url,
      url: url,
      title: title,
      visitedAt: DateTime(2026, 12, 13),
      profileId: profile,
      isFavorite: fav,
    );

void main() {
  group('resolve', () {
    test('alamat dibuka langsung, kata kunci dicari', () {
      final a = Omnibox.resolve('contoh.com')!;
      expect(a.isSearch, isFalse);
      expect(a.url, 'https://contoh.com');
      final s = Omnibox.resolve('harga laptop')!;
      expect(s.isSearch, isTrue);
      expect(Uri.parse(s.url).host, 'duckduckgo.com');
      expect(Uri.parse(s.url).queryParameters['q'], 'harga laptop');
      expect(Omnibox.resolve('kucing')!.isSearch, isTrue);
    });

    test('nama berkas dan teks aneh tidak dikira domain', () {
      expect(Omnibox.resolve('laporan.pdf')!.isSearch, isTrue);
      expect(Omnibox.resolve('file.txt')!.isSearch, isTrue);
    });

    test('localhost dan IP dikenali sebagai alamat', () {
      expect(Omnibox.resolve('localhost:8080/x')!.isSearch, isFalse);
      expect(Omnibox.resolve('192.168.1.1')!.isSearch, isFalse);
    });

    test('skema berbahaya dan userinfo ditolak (gagal tertutup)', () {
      expect(Omnibox.resolve('javascript:alert(1)'), isNull);
      expect(Omnibox.resolve('data:text/html,hai'), isNull);
      expect(Omnibox.resolve('file:///etc/passwd'), isNull);
      expect(Omnibox.resolve('https://user:pw@contoh.com'), isNull);
      expect(Omnibox.resolve('   '), isNull);
    });

    test('hasil selalu lolos UrlPolicy.normalize dan https/http', () {
      for (final input in ['contoh.com', 'a b c', 'http://x.org/p?q=1', 'halo dunia 100%']) {
        final r = Omnibox.resolve(input)!;
        expect(UrlPolicy.normalize(r.url), isNotNull, reason: input);
        expect(Uri.parse(r.url).scheme, anyOf('http', 'https'));
      }
    });

    test('wilayah pencarian mengikuti bahasa profil', () {
      final g = Uri.parse(Omnibox.resolve('kopi', engine: SearchEngine.google, language: 'id-ID')!.url);
      expect(g.queryParameters['hl'], 'id');
      expect(g.queryParameters['gl'], 'ID');
      final d = Uri.parse(Omnibox.resolve('coffee', language: 'en-US')!.url);
      expect(d.queryParameters['kl'], 'us-en');
    });
  });

  group('tempel', () {
    test('ambil alamat dari teks bagikan dan buang pelacak', () {
      expect(
        Omnibox.cleanPasted('Lihat ini https://a.com/p?utm_source=x&id=5&fbclid=z#top. Mantap'),
        'https://a.com/p?id=5#top',
      );
      expect(Omnibox.cleanPasted('  https://a.com/?utm_medium=m \n'), 'https://a.com/');
    });

    test('tanpa alamat, teks dikembalikan apa adanya', () {
      expect(Omnibox.cleanPasted('  harga laptop  '), 'harga laptop');
    });
  });

  group('saran', () {
    final list = [
      h('https://berita.com/laptop', title: 'Berita laptop'),
      h('https://laptopku.id/', title: 'Toko'),
      h('https://rahasia.com/', title: 'Profil B', profile: 'B'),
      h('https://www.laptop-favorit.com/', title: 'Fav', fav: true, profile: 'A'),
    ];

    test('hanya riwayat profil aktif', () {
      final r = Omnibox.rankSuggestions(list, 'rahasia', profileId: 'A');
      expect(r, isEmpty);
      expect(Omnibox.rankSuggestions(list, '', profileId: 'A').any((e) => e.url.contains('rahasia')), isFalse);
    });

    test('favorit dulu, lalu awal domain, lalu cocok di mana saja', () {
      final r = Omnibox.rankSuggestions(list, 'laptop', profileId: 'A');
      expect(r.map((e) => e.url).toList(), [
        'https://www.laptop-favorit.com/',
        'https://laptopku.id/',
        'https://berita.com/laptop',
      ]);
    });
  });
}
