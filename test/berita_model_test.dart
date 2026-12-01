import 'package:flutter_test/flutter_test.dart';
import 'package:pku_gamping_app/models/berita_model.dart';

void main() {
  group('Berita.fromJson', () {
    test('parses published news fields from the API', () {
      final news = Berita.fromJson({
        'id_berita': 12,
        'judul_berita': 'Informasi layanan',
        'gambar_berita': 'uploads/berita/layanan.jpg',
        'tanggal_publikasi': '2026-11-30',
        'status_publikasi': 'published',
        'isi_berita': 'Isi lengkap berita.',
      }, requireContent: true);

      expect(news.id, '12');
      expect(news.title, 'Informasi layanan');
      expect(news.imagePath, 'uploads/berita/layanan.jpg');
      expect(news.publicationDate, '2026-11-30');
      expect(news.content, 'Isi lengkap berita.');
      expect(news.isPublished, isTrue);
    });

    test('does not mark unpublished news as visible', () {
      final news = Berita.fromJson({
        'id_berita': 13,
        'judul_berita': 'Draft',
        'status_publikasi': 'draft',
      });

      expect(news.isPublished, isFalse);
    });

    test('accepts news when the published-only API omits publication status', () {
      final news = Berita.fromJson({
        'id_berita': 15,
        'judul_berita': 'Berita dari API',
      });

      expect(news.isPublished, isTrue);
    });

    test('requires full content for detail responses', () {
      expect(
        () => Berita.fromJson(
          {
            'id_berita': 14,
            'judul_berita': 'Berita tanpa isi',
            'status_publikasi': 'published',
          },
          requireContent: true,
        ),
        throwsFormatException,
      );
    });
  });
}
