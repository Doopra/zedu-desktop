import 'package:zedu/core/core.dart';

class SecureStorageService {
  SecureStorageService({String accessTokenKey = defaultAccessTokenKey})
    : _storage = const FlutterSecureStorage(),
      _accessTokenKey = accessTokenKey;

  final FlutterSecureStorage _storage;

  static const defaultAccessTokenKey = 'access_token';

  /// Where the session for another backend is kept (`--cli --api <url>`):
  /// one key per host and port, apart from the default backend's.
  static String accessTokenKeyFor(String apiBaseUrl) {
    final uri = Uri.tryParse(apiBaseUrl.trim());
    final host = uri == null || uri.host.isEmpty
        ? apiBaseUrl.trim()
        : uri.hasPort
        ? '${uri.host}:${uri.port}'
        : uri.host;
    return '$defaultAccessTokenKey@$host';
  }

  /// [key] for the named CLI session (`--cli --session <name>`), so each
  /// one is signed in on its own; [key] itself without one.
  static String withSession(String key, String? session) {
    final name = session?.trim() ?? '';
    return name.isEmpty ? key : '$key#$name';
  }

  final String _accessTokenKey;

  /// Token kept for this run only, never written to disk.
  String? _sessionToken;

  /// With [persist] false ("Remember me" unticked) the token lives in memory
  /// only, so the next launch starts signed out.
  Future<void> saveAccessToken(String token, {bool persist = true}) async {
    if (persist) {
      _sessionToken = null;
      await _storage.write(key: _accessTokenKey, value: token);
    } else {
      _sessionToken = token;
      await _storage.delete(key: _accessTokenKey);
    }
  }

  /// Swaps in a new token for the signed-in session, keeping whether it is
  /// remembered across launches the same as when the user signed in.
  Future<void> replaceAccessToken(String token) =>
      saveAccessToken(token, persist: _sessionToken == null);

  Future<String?> getAccessToken() async =>
      _sessionToken ?? await _storage.read(key: _accessTokenKey);

  Future<void> deleteAccessToken() async {
    _sessionToken = null;
    await _storage.delete(key: _accessTokenKey);
  }

  Future<void> writeData(String key, String value) =>
      _storage.write(key: key, value: value);
  Future<String?> readData(String key) => _storage.read(key: key);

  Future<void> deleteValue(String key) => _storage.delete(key: key);

  /// Every stored key and value, for removing a group of keys by prefix.
  Future<Map<String, String>> readAll() => _storage.readAll();

  Future<void> clearAll() async {
    _sessionToken = null;
    await _storage.deleteAll();
  }
}
