import 'package:shared_preferences/shared_preferences.dart';

/// Persisted connection settings (base URL + auth token).
class AppSettings {
  static const _kBaseUrl = 'base_url';
  static const _kToken = 'auth_token';
  static const _kUsername = 'username';

  final String baseUrl;
  final String token;

  /// Last username used to sign in (for prefilling the login form).
  final String username;

  const AppSettings({
    required this.baseUrl,
    required this.token,
    this.username = '',
  });

  bool get isConfigured => baseUrl.isNotEmpty && token.isNotEmpty;

  static Future<AppSettings> load() async {
    final p = await SharedPreferences.getInstance();
    return AppSettings(
      baseUrl: p.getString(_kBaseUrl) ?? '',
      token: p.getString(_kToken) ?? '',
      username: p.getString(_kUsername) ?? '',
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kBaseUrl, baseUrl);
    await p.setString(_kToken, token);
    await p.setString(_kUsername, username);
  }

  /// "https://host:8000/" -> "https://host:8000"
  static String normalizeBaseUrl(String input) {
    var s = input.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  /// Accepts either "abc123" or "Token abc123" and stores just the key.
  static String normalizeToken(String input) {
    var s = input.trim();
    if (s.toLowerCase().startsWith('token ')) s = s.substring(6).trim();
    return s;
  }
}
