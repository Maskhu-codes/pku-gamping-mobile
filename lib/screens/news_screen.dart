import 'package:flutter/material.dart';
import 'package:pku_gamping_app/core/routes/app_router.dart';
import 'package:pku_gamping_app/core/network/berita_image_url.dart';
import 'package:pku_gamping_app/models/berita_model.dart';
import 'package:pku_gamping_app/screens/home_widgets/home_constants.dart';
import 'package:pku_gamping_app/services/berita_service.dart';

class NewsScreen extends StatefulWidget {
  const NewsScreen({super.key});

  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> {
  static const int _perPage = 10;

  final List<Berita> _news = [];
  int _page = 1;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadNews();
  }

  Future<void> _loadNews({bool loadMore = false}) async {
    if (loadMore && (_isLoadingMore || !_hasMore)) return;
    if (loadMore) {
      setState(() {
        _isLoadingMore = true;
        _errorMessage = null;
      });
    } else {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
        if (_news.isNotEmpty) {
          _page = 1;
          _hasMore = true;
          _news.clear();
        }
      });
    }

    final requestedPage = loadMore ? _page + 1 : 1;
    try {
      final loadedNews = await BeritaService.getListBerita(
        page: requestedPage,
        perPage: _perPage,
      );
      if (!mounted) return;
      setState(() {
        _news.addAll(loadedNews);
        _page = requestedPage;
        _hasMore = loadedNews.length == _perPage;
        _isLoading = false;
        _isLoadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
        _isLoadingMore = false;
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
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded),
          color: kHomeInk,
          tooltip: 'Kembali',
        ),
        title: const Text(
          'Berita Terkini',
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
    if (_isLoading && _news.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: kHomePrimaryBlue),
      );
    }
    if (_errorMessage != null && _news.isEmpty) {
      return _StatusMessage(
        message: _errorMessage!,
        actionLabel: 'Coba lagi',
        onAction: _loadNews,
      );
    }
    if (_news.isEmpty) {
      return const _StatusMessage(message: 'Belum ada berita untuk ditampilkan.');
    }

    final showFooter = _hasMore || _isLoadingMore || _errorMessage != null;
    return RefreshIndicator(
      onRefresh: _loadNews,
      child: GridView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
          childAspectRatio: 0.72,
        ),
        itemCount: _news.length + (showFooter ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == _news.length) {
            return _LoadMoreCard(
              isLoading: _isLoadingMore,
              errorMessage: _errorMessage,
              onTap: () => _loadNews(loadMore: true),
            );
          }
          return _NewsCard(news: _news[index]);
        },
      ),
    );
  }
}

class _NewsCard extends StatelessWidget {
  const _NewsCard({required this.news});

  final Berita news;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.pushNamed(
          context,
          AppRoutes.newsDetail,
          arguments: news.id,
        ),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kHomeCardBorder),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0617233B),
                blurRadius: 10,
                offset: Offset(0, 3),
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
                      Text(
                        news.title,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kHomeInk,
                          fontFamily: kHomeFontFamily,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                        ),
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          const Icon(
                            Icons.calendar_today_outlined,
                            color: kHomeMuted,
                            size: 13,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              news.publicationDate ??
                                  'Tanggal tidak tersedia',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: kHomeMuted,
                                fontFamily: kHomeFontFamily,
                                fontSize: 10,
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
          size: 38,
        ),
      ),
    );
  }
}

class _LoadMoreCard extends StatelessWidget {
  const _LoadMoreCard({
    required this.isLoading,
    required this.errorMessage,
    required this.onTap,
  });

  final bool isLoading;
  final String? errorMessage;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: isLoading
          ? const CircularProgressIndicator(color: kHomePrimaryBlue)
          : TextButton.icon(
              onPressed: onTap,
              icon: Icon(
                errorMessage == null ? Icons.expand_more : Icons.refresh,
              ),
              label: Text(
                errorMessage == null ? 'Muat berita selanjutnya' : 'Coba lagi',
                textAlign: TextAlign.center,
              ),
            ),
    );
  }
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage({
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
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kHomeInk,
                fontFamily: kHomeFontFamily,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
