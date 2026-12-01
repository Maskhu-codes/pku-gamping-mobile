import 'package:dio/dio.dart';
import 'package:pku_gamping_app/core/network/api_client.dart';
import 'package:pku_gamping_app/models/berita_model.dart';

class BeritaService {
  BeritaService._();

  static Future<List<Berita>> getListBerita({
    required int page,
    int perPage = 10,
  }) async {
    if (page < 1) {
      throw ArgumentError.value(page, 'page', 'Harus minimal 1.');
    }
    if (perPage < 1 || perPage > 50) {
      throw ArgumentError.value(perPage, 'perPage', 'Harus antara 1 dan 50.');
    }

    try {
      final response = await ApiClient.dio.get(
        '/berita/list',
        queryParameters: {'page': page, 'per_page': perPage},
      );
      final payload = _responsePayload(response.data);
      final rawList = _findList(payload);

      return rawList
          .map(
            (item) => Berita.fromJson(
              Map<String, dynamic>.from(item as Map),
            ),
          )
          .where((news) => news.isPublished)
          .toList(growable: false);
    } on DioException catch (error) {
      throw Exception(ApiClient.extractErrorMessage(error));
    } catch (error) {
      if (error is Exception || error is ArgumentError) rethrow;
      throw Exception('Gagal memuat daftar berita: $error');
    }
  }

  static Future<Berita> getDetailBerita(String idBerita) async {
    final id = idBerita.trim();
    if (id.isEmpty) {
      throw ArgumentError.value(idBerita, 'idBerita', 'Tidak boleh kosong.');
    }

    try {
      final response = await ApiClient.dio.get(
        '/berita/detail',
        queryParameters: {'id_berita': id},
      );
      final payload = _responsePayload(response.data);
      final rawDetail = _findDetail(payload);
      final news = Berita.fromJson(
        Map<String, dynamic>.from(rawDetail as Map),
        requireContent: true,
      );

      if (!news.isPublished) {
        throw const FormatException('Berita ini tidak dipublikasikan.');
      }
      return news;
    } on DioException catch (error) {
      throw Exception(ApiClient.extractErrorMessage(error));
    } catch (error) {
      if (error is Exception || error is ArgumentError) rethrow;
      throw Exception('Gagal memuat detail berita: $error');
    }
  }

  static Object? _responsePayload(Object? responseData) {
    if (responseData is Map) {
      final body = Map<String, dynamic>.from(responseData);
      final status = body['status']?.toString().toLowerCase();
      if (body['status'] == false ||
          status == '0' ||
          status == 'failed' ||
          status == 'error') {
        throw Exception(
          body['message']?.toString() ?? 'Permintaan berita gagal.',
        );
      }
      return body['data'] ?? body['berita'] ?? body;
    }
    return responseData;
  }

  static List<dynamic> _findList(Object? payload) {
    if (payload is List) return payload;
    if (payload is Map) {
      for (final key in ['berita', 'items', 'list', 'results', 'data']) {
        final value = payload[key];
        if (value is List) return value;
      }
    }
    throw const FormatException('Format daftar berita dari server tidak valid.');
  }

  static Object? _findDetail(Object? payload) {
    if (payload is Map) {
      for (final key in ['berita', 'item', 'data']) {
        final value = payload[key];
        if (value is Map) return value;
      }
      return payload;
    }
    throw const FormatException('Format detail berita dari server tidak valid.');
  }
}
