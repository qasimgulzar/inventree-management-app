/// Connection settings for a single server (base URL + auth token).
///
/// Usernames and passwords are never stored; the token is the only credential
/// kept, per server, in [ServerRegistry].
class AppSettings {
  final String baseUrl;
  final String token;

  const AppSettings({
    required this.baseUrl,
    required this.token,
  });

  bool get isConfigured => baseUrl.isNotEmpty && token.isNotEmpty;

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
