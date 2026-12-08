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

class PartCategory {
  final int pk;
  final String name;
  final int? parent;
  final List<int> parameters;

  const PartCategory({
    required this.pk,
    required this.name,
    this.parent,
    this.parameters = const [],
  });

  factory PartCategory.fromJson(Map<String, dynamic> j) => PartCategory(
        pk: (j['pk'] as num).toInt(),
        name: (j['name'] ?? '').toString(),
        parent: (j['parent'] as num?)?.toInt(),
        parameters: (j['parameters'] as List?)
                ?.whereType<num>()
                .map((e) => e.toInt())
                .toList() ??
            const [],
      );
}

class ParameterTemplate {
  final int pk;
  final String name;
  final String? units;
  final bool checkbox;
  final List<String> choices;
  final bool enabled;
  final String? description;
  final String? modelType;

  const ParameterTemplate({
    required this.pk,
    required this.name,
    this.units,
    this.checkbox = false,
    this.choices = const [],
    this.enabled = true,
    this.description,
    this.modelType,
  });

  /// InvenTree versions differ: `choices` may be a list or a JSON string.
  static List<String> _choicesFrom(dynamic value) {
    if (value is List) {
      return value.map((e) => e.toString()).toList();
    }
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return const [];
      if (trimmed.startsWith('[')) {
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is List) {
            return decoded.map((e) => e.toString()).toList();
          }
        } catch (_) {
          // Not JSON; treat the raw string as a single choice below.
        }
      }
      return [trimmed];
    }
    return const [];
  }

  factory ParameterTemplate.fromJson(Map<String, dynamic> j) {
    final units = (j['units'] as String?)?.trim();
    final description = (j['description'] as String?)?.trim();
    final modelType = (j['model_type'] as String?)?.trim();
    final enabled = j['enabled'];
    return ParameterTemplate(
      pk: (j['pk'] as num).toInt(),
      name: (j['name'] ?? '').toString(),
      units: units == null || units.isEmpty ? null : units,
      checkbox: j['checkbox'] == true,
      choices: _choicesFrom(j['choices']),
      enabled: enabled != false && enabled != 'false',
      description:
          description == null || description.isEmpty ? null : description,
      modelType: modelType == null || modelType.isEmpty ? null : modelType,
    );
  }

  bool get isPartTemplate =>
      modelType == null || modelType!.isEmpty || modelType == 'part';
}

class PartParameter {
  final int pk;
  final int template;
  final String modelType;
  final int modelId;
  final String data;

  const PartParameter({
    required this.pk,
    required this.template,
    required this.modelType,
    required this.modelId,
    required this.data,
  });

  factory PartParameter.fromJson(Map<String, dynamic> j) => PartParameter(
        pk: (j['pk'] as num).toInt(),
        template: (j['template'] as num).toInt(),
        modelType: (j['model_type'] ?? '').toString(),
        modelId: (j['model_id'] as num?)?.toInt() ?? 0,
        data: (j['data'] ?? '').toString(),
      );
}

class ApiException implements Exception {
  final String message;
  final int? status;
  final Map<String, List<String>>? fieldErrors;

  ApiException(this.message, {this.status, this.fieldErrors});

  @override
  String toString() => message;
}

/// Fetches every page of a list endpoint, following DRF `next` links.
Future<List<Map<String, dynamic>>> _fetchAllPages(
  AppSettings settings,
  String path,
) async {
  final headers = {
    'Authorization': 'Token ${settings.token}',
    'Accept': 'application/json',
  };
  final items = <Map<String, dynamic>>[];
  String? url = '${settings.baseUrl}$path';
  while (url != null) {
    final res = await http
        .get(Uri.parse(url), headers: headers)
        .timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) {
      throw ApiException(
        'Request failed (${res.statusCode}): ${PartsApi._short(res.body)}',
        status: res.statusCode,
      );
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is List) {
      items.addAll(decoded.whereType<Map<String, dynamic>>());
      url = null;
    } else if (decoded is Map && decoded['results'] is List) {
      items.addAll(
          (decoded['results'] as List).whereType<Map<String, dynamic>>());
      final next = decoded['next'];
      if (next is String && next.isNotEmpty) {
        url = next.startsWith('http') ? next : '${settings.baseUrl}$next';
      } else {
        url = null;
      }
    } else {
      throw ApiException('Unexpected response format');
    }
  }
  return items;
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

  /// POST /api/part/ (multipart) with an optional WebP image.
  Future<Part> createPart({
    required String name,
    String? description,
    String? ipn,
    int? categoryPk,
    Uint8List? image,
  }) async {
    final uri = Uri.parse('${settings.baseUrl}/api/part/');
    final req = http.MultipartRequest('POST', uri)
      ..headers.addAll(authHeaders);
    req.fields['name'] = name;
    req.fields['copy_category_parameters'] = 'true';
    if (description != null && description.isNotEmpty) {
      req.fields['description'] = description;
    }
    if (ipn != null && ipn.isNotEmpty) req.fields['IPN'] = ipn;
    if (categoryPk != null) req.fields['category'] = '$categoryPk';
    if (image != null && image.isNotEmpty) {
      req.files.add(http.MultipartFile.fromBytes(
        'image',
        image,
        filename: 'part_${DateTime.now().millisecondsSinceEpoch}.webp',
        contentType: MediaType('image', 'webp'),
      ));
    }
    final streamed = await req.send().timeout(const Duration(seconds: 120));
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ParametersApi._error('Create', res);
    }
    return Part.fromJson(
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  /// PATCH /api/part/{pk}/ with JSON fields (used when retrying a save).
  Future<Part> updatePart(
    int pk, {
    required String name,
    String? description,
    String? ipn,
    int? categoryPk,
  }) async {
    final res = await http
        .patch(
          Uri.parse('${settings.baseUrl}/api/part/$pk/'),
          headers: {...authHeaders, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'name': name,
            'description': description ?? '',
            'IPN': ipn ?? '',
            'category': categoryPk,
          }),
        )
        .timeout(const Duration(seconds: 60));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ParametersApi._error('Update', res);
    }
    return Part.fromJson(
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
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
      Uri.parse('$baseUrl/api/user/me/token/?name=InventreeManager'),
      headers: {'Authorization': basic, 'Accept': 'application/json'},
    ).timeout(_timeout);

    if (res.statusCode == 404 || res.statusCode == 405) {
      res = await http.post(
        Uri.parse('$baseUrl/api/user/token/'),
        headers: {'Accept': 'application/json'},
        body: {
          'username': username,
          'password': password,
          'name': 'InventreeManager',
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

/// Part categories (all pages), used by the Add Part picker.
class CategoriesApi {
  final AppSettings settings;
  CategoriesApi(this.settings);

  Future<List<PartCategory>> listAll() async {
    final items = await _fetchAllPages(settings, '/api/part/category/');
    return items.map(PartCategory.fromJson).toList();
  }
}

/// Parameter templates and part parameter values.
class ParametersApi {
  final AppSettings settings;
  ParametersApi(this.settings);

  Map<String, String> get authHeaders => {
        'Authorization': 'Token ${settings.token}',
        'Accept': 'application/json',
      };

  /// Part templates the Add part form knows how to edit.
  static const corePartTemplateNames = ['Symbol', 'Footprint', 'Value'];

  Future<List<ParameterTemplate>> templates() async {
    final items = await _fetchAllPages(settings, '/api/parameter/template/');
    return items.map(ParameterTemplate.fromJson).toList();
  }

  /// POST /api/parameter/template/ for a part template.
  Future<ParameterTemplate> createTemplate(String name) async {
    final res = await http
        .post(
          Uri.parse('${settings.baseUrl}/api/parameter/template/'),
          headers: {...authHeaders, 'Content-Type': 'application/json'},
          body: jsonEncode({'name': name, 'model_type': 'part'}),
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _error('Create template', res);
    }
    return ParameterTemplate.fromJson(
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  /// Lists templates, creating any of [names] that do not exist yet.
  Future<List<ParameterTemplate>> ensureTemplates(List<String> names) async {
    var templates = await this.templates();
    final missing = [
      for (final name in names)
        if (!templates.any((t) =>
            t.isPartTemplate && t.name.toLowerCase() == name.toLowerCase()))
          name,
    ];
    if (missing.isEmpty) return templates;
    for (final name in missing) {
      try {
        await createTemplate(name);
      } on ApiException {
        // Creation may fail on older servers or race with another client;
        // the re-fetch below reflects whatever actually exists.
      }
    }
    return this.templates();
  }

  Future<List<PartParameter>> listForPart(int partPk) async {
    final items = await _fetchAllPages(
        settings, '/api/parameter/?model_type=part&model_id=$partPk');
    return items
        .map(PartParameter.fromJson)
        .where((p) => p.modelType == 'part' && p.modelId == partPk)
        .toList();
  }

  Future<PartParameter> create({
    required int template,
    required int modelId,
    required String data,
  }) async {
    final res = await http
        .post(
          Uri.parse('${settings.baseUrl}/api/parameter/'),
          headers: {...authHeaders, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'template': template,
            'model_type': 'part',
            'model_id': modelId,
            'data': data,
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _error('Create parameter', res);
    }
    return PartParameter.fromJson(
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  Future<PartParameter> update(int pk, String data) async {
    final res = await http
        .patch(
          Uri.parse('${settings.baseUrl}/api/parameter/$pk/'),
          headers: {...authHeaders, 'Content-Type': 'application/json'},
          body: jsonEncode({'data': data}),
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _error('Update parameter', res);
    }
    return PartParameter.fromJson(
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  static ApiException _error(String action, http.Response res) {
    String? detail;
    Map<String, List<String>>? fields;
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        final parts = <String>[];
        decoded.forEach((key, value) {
          if (value is List) {
            final list = value.map((e) => e.toString()).toList();
            fields ??= {};
            fields![key] = list;
            parts.add('$key: ${list.join(' ')}');
          } else if (value is String) {
            parts.add(value);
          }
        });
        if (parts.isNotEmpty) detail = parts.join('; ');
      }
    } catch (_) {
      // Non-JSON body; fall back to a truncated raw body.
    }
    return ApiException(
      '$action failed (${res.statusCode}): '
      '${detail ?? PartsApi._short(res.body)}',
      status: res.statusCode,
      fieldErrors: fields,
    );
  }
}
