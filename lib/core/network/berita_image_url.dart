import 'package:pku_gamping_app/core/network/api_client.dart';

String? resolveBeritaImageUrl(String? imagePath) {
  final path = imagePath?.trim();
  if (path == null || path.isEmpty) return null;

  final imageUri = Uri.tryParse(path);
  if (imageUri != null && imageUri.hasScheme) return path;

  final baseUri = Uri.parse(ApiClient.baseUrl);
  if (path.startsWith('//')) return '${baseUri.scheme}:$path';
  if (path.startsWith('/')) {
    return baseUri.replace(path: path).toString();
  }

  final serverPath = baseUri.path.replaceFirst(
    RegExp(r'/index\.php/api/?$'),
    '',
  );
  final normalizedBase = serverPath.endsWith('/')
      ? serverPath.substring(0, serverPath.length - 1)
      : serverPath;
  return baseUri
      .replace(path: '$normalizedBase/$path')
      .toString();
}
