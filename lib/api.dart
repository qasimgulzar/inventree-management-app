import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'settings.dart';

const String kBlankThumbnail = '/static/img/blank_image.thumbnail.png';

class Part {
  final int pk;
  final String name;
  final String? thumbnail;
  final String? image;

  const Part({
    required this.pk,
    required this.name,
    this.thumbnail,
    this.image,
  });

  factory Part.fromJson(Map<String, dynamic> j) => Part(
        pk: (j['pk'] as num).toInt(),
        name: (j['name'] ?? j['full_name'] ?? '').toString(),
        thumbnail: j['thumbnail'] as String?,
        image: j['image'] as String?,
      );

  bool get hasBlankImage =>
      thumbnail == null || thumbnail!.isEmpty || thumbnail == kBlankThumbnail;
}

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class PartsApi {
  final AppSettings settings;
  PartsApi(this.settings);

  Map<String, String> get authHeaders => {
        'Authorization': 'Token ${settings.token}',
        'Accept': 'application/json',
      };

  /// BASE_URL + thumbnail (or the value itself if it is already absolute).
  String resolveUrl(String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    final p = path.startsWith('/') ? path : '/$path';
    return '${settings.baseUrl}$p';
  }

  Future<List<Part>> listParts() async {
    final uri = Uri.parse('${settings.baseUrl}/api/part/');
    final res = await http
        .get(uri, headers: authHeaders)
        .timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) {
      throw ApiException(
          'List failed (${res.statusCode}): ${_short(res.body)}');
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    // Plain array, or a paginated {"results": [...]} response.
    final List items = decoded is List
        ? decoded
        : (decoded is Map && decoded['results'] is List
            ? decoded['results'] as List
            : throw ApiException('Unexpected response format'));
    return items
        .whereType<Map<String, dynamic>>()
        .map(Part.fromJson)
        .toList();
  }

  /// PATCH /api/part/{pk}/ with multipart field "image".
  Future<Part> uploadImage(int pk, Uint8List webpBytes) async {
    final uri = Uri.parse('${settings.baseUrl}/api/part/$pk/');
    final req = http.MultipartRequest('PATCH', uri)
      ..headers.addAll(authHeaders)
      ..files.add(http.MultipartFile.fromBytes(
        'image',
        webpBytes,
        filename: 'part_${pk}_${DateTime.now().millisecondsSinceEpoch}.webp',
        contentType: MediaType('image', 'webp'),
      ));
    final streamed = await req.send().timeout(const Duration(seconds: 120));
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(
          'Upload failed (${res.statusCode}): ${_short(res.body)}');
    }
    return Part.fromJson(
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  static String _short(String s) => s.length > 300 ? '${s.substring(0, 300)}…' : s;
}
