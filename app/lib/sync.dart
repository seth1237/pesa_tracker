import 'dart:convert';

import 'package:http/http.dart' as http;

import 'db.dart';
import 'models.dart';

/// Pushes local changes, then pulls everything newer than the last sync.
/// Raw SMS text is never stored or sent.
Future<void> syncNow(Store store) async {
  final url = await store.get('url');
  final token = await store.get('token');
  if (url == null || token == null || url.isEmpty || token.isEmpty) {
    throw Exception('Set the server address and token first.');
  }
  // A new server address starts from the beginning.
  var since = int.parse(await store.get('seq:$url') ?? '0');
  while (true) {
    final changes = await store.dirty(500);
    final res = await http
        .post(
          Uri.parse('${url.replaceAll(RegExp(r'/+$'), '')}/sync'),
          headers: {
            'authorization': 'Bearer $token',
            'content-type': 'application/json',
          },
          body: jsonEncode({
            'since': since,
            // needs_review stays on the phone only.
            'changes': [
              for (final t in changes)
                t.toMap()..remove('needs_review'),
            ],
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw Exception('Server replied ${res.statusCode}');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    await store.applyRemote([
      for (final m in data['changes'] as List) Tx.fromMap(m as Map<String, dynamic>),
    ]);
    await store.markSynced(changes);
    since = data['seq'] as int;
    await store.set('seq:$url', '$since');
    if (changes.length < 500) return;
  }
}
