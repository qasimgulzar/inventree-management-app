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

  /// Total quantity currently in stock (InvenTree `in_stock`).
  final double inStock;

  /// Number of distinct stock items for this part.
  final int stockItemCount;

  /// Units of measure for the stock quantity, if defined.
  final String? units;

  const Part({
    required this.pk,
    required this.name,
    this.thumbnail,
    this.image,
    this.inStock = 0,
    this.stockItemCount = 0,
    this.units,
  });

  factory Part.fromJson(Map<String, dynamic> j) => Part(
        pk: (j['pk'] as num).toInt(),
        name: (j['name'] ?? j['full_name'] ?? '').toString(),
        thumbnail: j['thumbnail'] as String?,
        image: j['image'] as String?,
        inStock: (j['in_stock'] as num?)?.toDouble() ?? 0,
        stockItemCount: (j['stock_item_count'] as num?)?.toInt() ?? 0,
        units: (j['units'] as String?)?.trim(),
      );

  bool get hasBlankImage =>
      thumbnail == null || thumbnail!.isEmpty || thumbnail == kBlankThumbnail;

  String get stockLabel {
    if (inStock <= 0) return 'Out of stock';
    final u = units == null || units!.isEmpty ? '' : ' $units';
    return '${formatQuantity(inStock)}$u in stock';
  }

  static String formatQuantity(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    var s = v.toStringAsFixed(2);
    if (s.endsWith('0')) s = s.substring(0, s.length - 1);
    return s;
  }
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

/// Exchanges username/password for an InvenTree API token.
class AuthApi {
  static const _timeout = Duration(seconds: 30);

  /// Returns a token via `GET /api/user/me/token/` (Basic auth).
  ///
  /// Falls back to the legacy `POST /api/user/token/` form endpoint used by
  /// older InvenTree servers.
  static Future<String> login({
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    final basic =
        'Basic ${base64Encode(utf8.encode('$username:$password'))}';

    var res = await http.get(
      Uri.parse('$baseUrl/api/user/me/token/?name=PhotoSync'),
      headers: {'Authorization': basic, 'Accept': 'application/json'},
    ).timeout(_timeout);

    if (res.statusCode == 404 || res.statusCode == 405) {
      res = await http.post(
        Uri.parse('$baseUrl/api/user/token/'),
        headers: {'Accept': 'application/json'},
        body: {
          'username': username,
          'password': password,
          'name': 'PhotoSync',
        },
      ).timeout(_timeout);
    }

    if (res.statusCode == 401 || res.statusCode == 403) {
      throw ApiException(
          'Invalid username or password (basic auth may be disabled, or MFA '
          'requires an API token).');
    }
    if (res.statusCode != 200) {
      throw ApiException(
          'Login failed (${res.statusCode}): ${PartsApi._short(res.body)}');
    }

    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    final token = decoded is Map ? decoded['token'] : null;
    if (token is! String || token.isEmpty) {
      throw ApiException('Login response did not contain a token');
    }
    return token;
  }
}
