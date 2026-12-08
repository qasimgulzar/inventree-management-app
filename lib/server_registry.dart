import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'settings.dart';

/// One saved server: address + API token. No usernames or passwords.
class SavedServer {
  final String baseUrl;
  final String token;

  const SavedServer({required this.baseUrl, required this.token});

  AppSettings toSettings() => AppSettings(baseUrl: baseUrl, token: token);

  Map<String, dynamic> toJson() => {'url': baseUrl, 'token': token};

  factory SavedServer.fromJson(Map<String, dynamic> j) => SavedServer(
        baseUrl: AppSettings.normalizeBaseUrl((j['url'] ?? '').toString()),
        token: AppSettings.normalizeToken((j['token'] ?? '').toString()),
      );
}

/// Persisted list of servers plus the long-term address list shown on the
/// login screen. Stored as one JSON blob so every update is a single write.
class ServerRegistry {
  static const storageKey = 'server_registry_v2';

  // Legacy single-server keys, migrated once and then removed.
  static const _legacyBaseUrl = 'base_url';
  static const _legacyToken = 'auth_token';
  static const _legacyUsername = 'username';

  final List<SavedServer> servers;
  final List<String> knownHosts;
  String activeUrl;

  ServerRegistry({
    List<SavedServer>? servers,
    List<String>? knownHosts,
    this.activeUrl = '',
  })  : servers = servers ?? [],
        knownHosts = knownHosts ?? [];

  SavedServer? get active {
    for (final server in servers) {
      if (server.baseUrl == activeUrl) return server;
    }
    return null;
  }

  bool get isEmpty => servers.isEmpty;

  static Future<ServerRegistry> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    ServerRegistry registry;
    if (raw != null) {
      try {
        registry = ServerRegistry.fromJson(
            jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        registry = ServerRegistry();
      }
    } else {
      registry = _migrate(prefs);
    }
    await registry._rememberServerHosts();
    await registry.save();
    await prefs.remove(_legacyBaseUrl);
    await prefs.remove(_legacyToken);
    await prefs.remove(_legacyUsername);
    return registry;
  }

  static ServerRegistry _migrate(SharedPreferences prefs) {
    final url =
        AppSettings.normalizeBaseUrl(prefs.getString(_legacyBaseUrl) ?? '');
    final token =
        AppSettings.normalizeToken(prefs.getString(_legacyToken) ?? '');
    final registry = ServerRegistry();
    if (url.isNotEmpty) {
      registry.knownHosts.add(url);
      if (token.isNotEmpty) {
        registry.servers.add(SavedServer(baseUrl: url, token: token));
        registry.activeUrl = url;
      }
    }
    return registry;
  }

  factory ServerRegistry.fromJson(Map<String, dynamic> j) {
    final servers = <SavedServer>[];
    for (final raw in (j['servers'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final server = SavedServer.fromJson(Map<String, dynamic>.from(raw));
      if (server.baseUrl.isEmpty || server.token.isEmpty) continue;
      if (servers.any((s) => s.baseUrl == server.baseUrl)) continue;
      servers.add(server);
    }

    final known = <String>[];
    for (final raw in (j['knownHosts'] as List? ?? const [])) {
      final url = AppSettings.normalizeBaseUrl(raw.toString());
      if (url.isEmpty || known.contains(url)) continue;
      known.add(url);
    }
    for (final server in servers) {
      if (!known.contains(server.baseUrl)) known.add(server.baseUrl);
    }

    var active = (j['activeUrl'] ?? '').toString();
    if (!servers.any((s) => s.baseUrl == active)) {
      active = servers.isEmpty ? '' : servers.first.baseUrl;
    }

    return ServerRegistry(
      servers: servers,
      knownHosts: known,
      activeUrl: active,
    );
  }

  Map<String, dynamic> toJson() => {
        'servers': [for (final server in servers) server.toJson()],
        'activeUrl': activeUrl,
        'knownHosts': knownHosts,
      };

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(toJson()));
  }

  Future<void> rememberHost(String url) async {
    final normalized = AppSettings.normalizeBaseUrl(url);
    if (normalized.isEmpty || knownHosts.contains(normalized)) return;
    knownHosts.add(normalized);
    await save();
  }

  /// Adds or updates a server (keyed by normalized address), remembers the
  /// address, and selects it when there is no usable active server yet.
  Future<void> upsert(SavedServer server) async {
    final baseUrl = AppSettings.normalizeBaseUrl(server.baseUrl);
    final token = AppSettings.normalizeToken(server.token);
    if (baseUrl.isEmpty || token.isEmpty) return;

    final entry = SavedServer(baseUrl: baseUrl, token: token);
    final index = servers.indexWhere((s) => s.baseUrl == baseUrl);
    if (index >= 0) {
      servers[index] = entry;
    } else {
      servers.add(entry);
    }
    if (!knownHosts.contains(baseUrl)) knownHosts.add(baseUrl);
    if (active == null) activeUrl = baseUrl;
    await save();
  }

  Future<void> activate(String url) async {
    final normalized = AppSettings.normalizeBaseUrl(url);
    if (!servers.any((s) => s.baseUrl == normalized)) return;
    if (activeUrl == normalized) return;
    activeUrl = normalized;
    await save();
  }

  /// Removes the server but keeps its address in [knownHosts]. If the active
  /// server is removed, the first remaining server becomes active.
  Future<void> remove(String url) async {
    servers.removeWhere((s) => s.baseUrl == url);
    if (activeUrl == url) {
      activeUrl = servers.isEmpty ? '' : servers.first.baseUrl;
    }
    await save();
  }

  Future<void> _rememberServerHosts() async {
    for (final server in servers) {
      if (!knownHosts.contains(server.baseUrl)) knownHosts.add(server.baseUrl);
    }
  }
}
