import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth.dart';
import 'db.dart';
import 'models.dart';

class OfflineSyncException implements Exception {
  final String message;
  OfflineSyncException([this.message = 'Offline — will sync when you are back online.']);
  @override
  String toString() => message;
}

/// Pushes local changes, then pulls everything newer than the last sync.
/// Raw SMS text is never stored or sent.
Future<void> syncNow(Store store, {bool quietOffline = false}) async {
  final session = await loadSession(store);
  if (session == null) {
    throw Exception('Sign in first to sync.');
  }
  final url = normalizeServerUrl(session.url);
  if (!await serverReachable(url)) {
    if (quietOffline) return;
    throw OfflineSyncException();
  }
  // A new server address starts from the beginning.
  var since = int.parse(await store.get('seq:$url') ?? '0');
  while (true) {
    final changes = await store.dirty(500);
    final res = await http
        .post(
          Uri.parse('$url/sync'),
          headers: {
            'authorization': 'Bearer ${session.token}',
            'content-type': 'application/json',
          },
          body: jsonEncode({
            'since': since,
            // needs_review stays on the phone only.
            'changes': [
              for (final t in changes) t.toMap()..remove('needs_review'),
            ],
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode == 401) {
      throw Exception('Session expired. Sign in again.');
    }
    if (res.statusCode != 200) {
      throw Exception('Server replied ${res.statusCode}');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    await store.applyRemote([
      for (final m in data['changes'] as List)
        Tx.fromMap(m as Map<String, dynamic>),
    ]);
    await store.markSynced(changes);
    since = data['seq'] as int;
    await store.set('seq:$url', '$since');
    if (changes.length < 500) return;
  }
}

/// Best-effort sync used when the app returns to the foreground.
Future<bool> syncWhenOnline(Store store) async {
  try {
    await syncNow(store, quietOffline: true);
    return true;
  } catch (_) {
    return false;
  }
}
