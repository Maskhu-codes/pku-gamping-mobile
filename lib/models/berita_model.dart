class Berita {
  const Berita({
    required this.id,
    required this.title,
    required this.imagePath,
    required this.publicationDate,
    required this.statusPublication,
    this.content,
  });

  final String id;
  final String title;
  final String? imagePath;
  final String? publicationDate;
  final String? statusPublication;
  final String? content;

  bool get isPublished {
    final status = statusPublication?.trim().toLowerCase();
    if (status == null || status.isEmpty) return true;
    return status == '1' ||
        status == 'true' ||
        status == 'publish' ||
        status == 'published' ||
        status == 'terbit';
  }

  factory Berita.fromJson(
    Map<String, dynamic> json, {
    bool requireContent = false,
  }) {
    final id = json['id_berita']?.toString().trim() ?? '';
    final title = json['judul_berita']?.toString().trim() ?? '';
    final content = json['isi_berita']?.toString();

    if (id.isEmpty) {
      throw const FormatException('ID berita tidak ditemukan.');
    }
    if (title.isEmpty) {
      throw const FormatException('Judul berita tidak ditemukan.');
    }
    if (requireContent && (content == null || content.trim().isEmpty)) {
      throw const FormatException('Isi lengkap berita tidak ditemukan.');
    }

    return Berita(
      id: id,
      title: title,
      imagePath: _optionalString(json['gambar_berita']),
      publicationDate: _optionalString(json['tanggal_publikasi']),
      statusPublication: _optionalString(json['status_publikasi']),
      content: content,
    );
  }

  static String? _optionalString(Object? value) {
    final stringValue = value?.toString().trim();
    return stringValue == null || stringValue.isEmpty ? null : stringValue;
  }
}
