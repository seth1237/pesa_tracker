import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'db.dart';

/// How long the app may stay idle before the local PIN is required again.
const idleLockAfter = Duration(minutes: 3);

/// Production sync API. Builds ship pointed at this host.
const defaultServerUrl = 'https://pesa.codewithseth.co.ke';

class AuthSession {
  final String url;
  final String token;
  final String email;
  final DateTime? expiresAt;

  const AuthSession({
    required this.url,
    required this.token,
    required this.email,
    this.expiresAt,
  });

  bool get isExpired {
    if (expiresAt == null) return false;
    // Refresh locally a day early so we do not surprise the user mid-sync.
    return DateTime.now().isAfter(expiresAt!.subtract(const Duration(days: 1)));
  }
}

String normalizeServerUrl(String raw) {
  var u = raw.trim().replaceAll(RegExp(r'/+$'), '');
  if (u.isEmpty) return u;
  if (!u.startsWith('http://') && !u.startsWith('https://')) {
    u = 'https://$u';
  }
  return u;
}

Future<bool> serverReachable(String url) async {
  final base = normalizeServerUrl(url);
  if (base.isEmpty) return false;
  try {
    final res = await http
        .get(Uri.parse('$base/health'))
        .timeout(const Duration(seconds: 6));
    return res.statusCode == 200;
  } catch (_) {
    return false;
  }
}

Future<AuthSession?> loadSession(Store store) async {
  final url = await store.get('url');
  final token = await store.get('token');
  final email = await store.get('email');
  if (url == null ||
      token == null ||
      email == null ||
      url.isEmpty ||
      token.isEmpty ||
      email.isEmpty) {
    return null;
  }
  final expRaw = await store.get('token_expires');
  DateTime? expiresAt;
  if (expRaw != null && expRaw.isNotEmpty) {
    expiresAt = DateTime.tryParse(expRaw);
  }
  final session = AuthSession(
    url: url,
    token: token,
    email: email,
    expiresAt: expiresAt,
  );
  if (session.isExpired) return null;
  return session;
}

Future<void> saveSession(Store store, AuthSession session) async {
  await store.set('url', normalizeServerUrl(session.url));
  await store.set('token', session.token);
  await store.set('email', session.email);
  await store.set(
    'token_expires',
    session.expiresAt?.toUtc().toIso8601String() ?? '',
  );
}

Future<void> clearSession(Store store) async {
  final url = await store.get('url');
  final token = await store.get('token');
  if (url != null && token != null && url.isNotEmpty && token.isNotEmpty) {
    try {
      await http
          .post(
            Uri.parse('${normalizeServerUrl(url)}/auth/logout'),
            headers: {'authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }
  await store.set('token', '');
  await store.set('email', '');
  await store.set('token_expires', '');
}

Future<AuthSession> registerAccount({
  required String email,
  required String password,
  String url = defaultServerUrl,
}) =>
    _authPost(
      url: url,
      path: '/auth/register',
      email: email,
      password: password,
      okStatuses: const {201},
    );

Future<AuthSession> loginAccount({
  required String email,
  required String password,
  String url = defaultServerUrl,
}) =>
    _authPost(
      url: url,
      path: '/auth/login',
      email: email,
      password: password,
      okStatuses: const {200},
    );

Future<AuthSession> _authPost({
  String url = defaultServerUrl,
  required String path,
  required String email,
  required String password,
  required Set<int> okStatuses,
}) async {
  final base = normalizeServerUrl(url.isEmpty ? defaultServerUrl : url);
  if (base.isEmpty) {
    throw Exception('Server address is not configured.');
  }
  if (!await serverReachable(base)) {
    throw Exception(
      'You need to be online to create an account or sign in. Check the server address and your connection.',
    );
  }
  late http.Response res;
  try {
    res = await http
        .post(
          Uri.parse('$base$path'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'email': email.trim().toLowerCase(),
            'password': password,
          }),
        )
        .timeout(const Duration(seconds: 20));
  } catch (_) {
    throw Exception(
      'Could not reach the server. Stay online to create an account or sign in.',
    );
  }
  Map<String, dynamic> body = {};
  try {
    body = jsonDecode(res.body) as Map<String, dynamic>;
  } catch (_) {}
  if (!okStatuses.contains(res.statusCode)) {
    throw Exception(body['error'] as String? ?? 'Request failed (${res.statusCode})');
  }
  final token = body['token'] as String?;
  if (token == null || token.isEmpty) {
    throw Exception('Server did not return a session.');
  }
  return AuthSession(
    url: base,
    token: token,
    email: (body['email'] as String?) ?? email.trim().toLowerCase(),
    expiresAt: DateTime.tryParse(body['expires_at'] as String? ?? ''),
  );
}

// --- Local opening PIN (offline) ------------------------------------------

String _randomSalt([int bytes = 16]) {
  final r = Random.secure();
  final b = List<int>.generate(bytes, (_) => r.nextInt(256));
  return base64Url.encode(b);
}

String hashPin(String pin, String salt) {
  final dig = sha256.convert(utf8.encode('$salt::$pin'));
  return dig.toString();
}

Future<bool> hasPin(Store store) async {
  final hash = await store.get('pin_hash');
  final salt = await store.get('pin_salt');
  return hash != null &&
      salt != null &&
      hash.isNotEmpty &&
      salt.isNotEmpty;
}

Future<void> setPin(Store store, String pin) async {
  final cleaned = pin.trim();
  if (!RegExp(r'^\d{4,6}$').hasMatch(cleaned)) {
    throw Exception('PIN must be 4 to 6 digits.');
  }
  final salt = _randomSalt();
  await store.set('pin_salt', salt);
  await store.set('pin_hash', hashPin(cleaned, salt));
}

Future<bool> verifyPin(Store store, String pin) async {
  final hash = await store.get('pin_hash');
  final salt = await store.get('pin_salt');
  if (hash == null || salt == null) return false;
  return hashPin(pin.trim(), salt) == hash;
}

Future<void> clearPin(Store store) async {
  await store.set('pin_hash', '');
  await store.set('pin_salt', '');
}

Future<void> markActive(Store store) async {
  await store.set(
    'last_active_ms',
    '${DateTime.now().millisecondsSinceEpoch}',
  );
}

Future<bool> shouldLockForIdle(Store store) async {
  if (!await hasPin(store)) return false;
  final raw = await store.get('last_active_ms');
  if (raw == null || raw.isEmpty) return true;
  final ms = int.tryParse(raw);
  if (ms == null) return true;
  final idle = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  return idle >= idleLockAfter;
}
