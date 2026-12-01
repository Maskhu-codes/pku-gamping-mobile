import 'package:flutter/material.dart';
import 'package:pku_gamping_app/core/network/berita_image_url.dart';
import 'package:pku_gamping_app/models/berita_model.dart';
import 'package:pku_gamping_app/screens/home_widgets/home_constants.dart';
import 'package:pku_gamping_app/services/berita_service.dart';

class NewsDetailScreen extends StatefulWidget {
  const NewsDetailScreen({required this.idBerita, super.key});

  final String idBerita;

  @override
  State<NewsDetailScreen> createState() => _NewsDetailScreenState();
}

class _NewsDetailScreenState extends State<NewsDetailScreen> {
  Berita? _news;
  String? _errorMessage;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadNews();
  }

  Future<void> _loadNews() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final news = await BeritaService.getDetailBerita(widget.idBerita);
      if (!mounted) return;
      setState(() {
        _news = news;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kHomePageBg,
      appBar: AppBar(
        backgroundColor: kHomePageBg,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text(
          'Detail Berita',
          style: TextStyle(
            color: kHomeInk,
            fontFamily: kHomeFontFamily,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: kHomePrimaryBlue),
      );
    }

    if (_errorMessage != null) {
      return _ErrorView(message: _errorMessage!, onRetry: _loadNews);
    }

    final news = _news;
    if (news == null) {
      return _ErrorView(
        message: 'Detail berita tidak tersedia.',
        onRetry: _loadNews,
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: _NewsImage(imagePath: news.imagePath, height: 230),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              const Icon(
                Icons.calendar_today_outlined,
                color: kHomeMuted,
                size: 15,
              ),
              const SizedBox(width: 7),
              Text(
                news.publicationDate ?? 'Tanggal publikasi tidak tersedia',
                style: const TextStyle(
                  color: kHomeMuted,
                  fontFamily: kHomeFontFamily,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            news.title,
            style: const TextStyle(
              color: kHomeInk,
              fontFamily: kHomeFontFamily,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 18),
          const Divider(color: kHomeDivider, height: 1),
          const SizedBox(height: 18),
          Text(
            news.content!,
            style: const TextStyle(
              color: kHomeInk,
              fontFamily: kHomeFontFamily,
              fontSize: 14,
              height: 1.7,
            ),
          ),
        ],
      ),
    );
  }
}

class _NewsImage extends StatelessWidget {
  const _NewsImage({required this.imagePath, this.height});

  final String? imagePath;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final imageUrl = resolveBeritaImageUrl(imagePath);
    final placeholder = Container(
      height: height,
      width: double.infinity,
      color: const Color(0xFFEFF6FF),
      child: const Center(
        child: Icon(
          Icons.newspaper_rounded,
          color: kHomePrimaryBlue,
          size: 48,
        ),
      ),
    );

    if (imageUrl == null) return placeholder;
    return Image.network(
      imageUrl,
      height: height,
      width: double.infinity,
      fit: BoxFit.cover,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return SizedBox(
          height: height,
          width: double.infinity,
          child: const Center(
            child: CircularProgressIndicator(color: kHomePrimaryBlue),
          ),
        );
      },
      errorBuilder: (context, error, stackTrace) => placeholder,
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: kHomeMuted,
              size: 38,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kHomeInk,
                fontFamily: kHomeFontFamily,
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: onRetry,
              child: const Text('Coba lagi'),
            ),
          ],
        ),
      ),
    );
  }
}
