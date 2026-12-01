import 'package:flutter/material.dart';
import 'package:pku_gamping_app/core/network/berita_image_url.dart';
import 'package:pku_gamping_app/core/routes/app_router.dart';
import 'package:pku_gamping_app/models/berita_model.dart';
import 'package:pku_gamping_app/services/berita_service.dart';

import 'home_constants.dart';

/// Bagian Informasi & Berita rumah sakit pada beranda.
class HomeNewsSection extends StatefulWidget {
  const HomeNewsSection({super.key});

  @override
  State<HomeNewsSection> createState() => _HomeNewsSectionState();
}

class _HomeNewsSectionState extends State<HomeNewsSection> {
  late Future<List<Berita>> _newsFuture;

  @override
  void initState() {
    super.initState();
    _newsFuture = _loadNews();
  }

  Future<List<Berita>> _loadNews() {
    return BeritaService.getListBerita(page: 1, perPage: 4);
  }

  void _retryLoading() {
    setState(() {
      _newsFuture = _loadNews();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Informasi & Berita',
                style: TextStyle(
                  color: kHomeInk,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  fontFamily: kHomeFontFamily,
                ),
              ),
              InkWell(
                onTap: () {
                  Navigator.pushNamed(context, AppRoutes.news);
                },
                borderRadius: BorderRadius.circular(6),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Text(
                    'Lihat Semua',
                    style: TextStyle(
                      color: kHomePrimaryBlue,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      fontFamily: kHomeFontFamily,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 195,
          child: FutureBuilder<List<Berita>>(
            future: _newsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(
                  child: CircularProgressIndicator(color: kHomePrimaryBlue),
                );
              }
              if (snapshot.hasError) {
                return _NewsStatus(
                  message: 'Berita gagal dimuat.',
                  actionLabel: 'Coba lagi',
                  onAction: _retryLoading,
                );
              }

              final news = snapshot.data ?? const <Berita>[];
              if (news.isEmpty) {
                return const _NewsStatus(
                  message: 'Belum ada berita untuk ditampilkan.',
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                scrollDirection: Axis.horizontal,
                itemCount: news.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(width: 14),
                itemBuilder: (context, index) => _NewsCard(news: news[index]),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _NewsCard extends StatelessWidget {
  const _NewsCard({required this.news});

  final Berita news;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 250,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.pushNamed(
            context,
            AppRoutes.newsDetail,
            arguments: news.id,
          ),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kHomeCardBorder),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0617233B),
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: _NewsImage(imagePath: news.imagePath),
                ),
                Expanded(
                  flex: 6,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            news.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: kHomeInk,
                              fontFamily: kHomeFontFamily,
                              height: 1.35,
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            const Icon(
                              Icons.calendar_today_outlined,
                              size: 11,
                              color: kHomeMuted,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                news.publicationDate ??
                                    'Tanggal tidak tersedia',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: kHomeMuted,
                                  fontFamily: kHomeFontFamily,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NewsImage extends StatelessWidget {
  const _NewsImage({required this.imagePath});

  final String? imagePath;

  @override
  Widget build(BuildContext context) {
    final imageUrl = resolveBeritaImageUrl(imagePath);
    if (imageUrl == null) return _placeholder();

    return SizedBox.expand(
      child: Image.network(
        imageUrl,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _placeholder(),
      ),
    );
  }

  Widget _placeholder() {
    return Container(
      width: double.infinity,
      color: const Color(0xFFEFF6FF),
      child: const Center(
        child: Icon(
          Icons.newspaper_rounded,
          color: kHomePrimaryBlue,
          size: 36,
        ),
      ),
    );
  }
}

class _NewsStatus extends StatelessWidget {
  const _NewsStatus({
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kHomeMuted,
                fontFamily: kHomeFontFamily,
                fontSize: 12,
              ),
            ),
            if (actionLabel != null && onAction != null)
              TextButton(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
          ],
        ),
      ),
    );
  }
}
