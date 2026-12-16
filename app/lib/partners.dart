import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth.dart';
import 'db.dart';
import 'insights.dart';
import 'models.dart';
import 'wins.dart';

const partnersConsentVersion = 'partners-v1-2026-12';

const neverSharedCopy = [
  'Exact amounts',
  'Payees and account names',
  'Balances',
  'Individual payments',
  'SMS text',
];

const nudgeFixedCopy =
    'A gentle nudge from your partner — keep going on your goals.';
const cheerFixedCopy = 'Your partner sent you a cheer. Nice work!';

class PartnerSnapshot {
  final String? goalName;
  final double? goalPct;
  final int streakWeeks;
  final List<String> badges;
  final String? weeklyBand; // below | near | above
  final Map<String, int>? purposeTotals; // cents, rounded

  const PartnerSnapshot({
    this.goalName,
    this.goalPct,
    this.streakWeeks = 0,
    this.badges = const [],
    this.weeklyBand,
    this.purposeTotals,
  });

  factory PartnerSnapshot.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const PartnerSnapshot();
    Map<String, int>? totals;
    final raw = j['purpose_totals'];
    if (raw is Map) {
      totals = {
        for (final e in raw.entries)
          e.key.toString(): (e.value as num).toInt(),
      };
    }
    return PartnerSnapshot(
      goalName: j['goal_name'] as String?,
      goalPct: (j['goal_pct'] as num?)?.toDouble(),
      streakWeeks: (j['streak_weeks'] as num?)?.toInt() ?? 0,
      badges: (j['badges'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      weeklyBand: j['weekly_band'] as String?,
      purposeTotals: totals,
    );
  }

  Map<String, dynamic> toJson() => {
        'goal_name': goalName,
        'goal_pct': goalPct,
        'streak_weeks': streakWeeks,
        'badges': badges,
        if (weeklyBand != null) 'weekly_band': weeklyBand,
        if (purposeTotals != null) 'purpose_totals': purposeTotals,
      };
}

class Partnership {
  final String id;
  final String status;
  final int sharingLevel;
  final String inviteCode;
  final String inviteLink;
  final String? inviteEmail;
  final String peerName;
  final String? peerEmail;
  final String role;
  final PartnerSnapshot? snapshot;
  final String? expiresAt;
  final String? acceptedAt;

  const Partnership({
    required this.id,
    required this.status,
    required this.sharingLevel,
    required this.inviteCode,
    required this.inviteLink,
    this.inviteEmail,
    required this.peerName,
    this.peerEmail,
    required this.role,
    this.snapshot,
    this.expiresAt,
    this.acceptedAt,
  });

  bool get isPending => status == 'pending';
  bool get isActive => status == 'active';
  bool get isPaused => status == 'paused';

  String get statusLabel => switch (status) {
        'pending' => 'Invite pending',
        'active' => 'On track',
        'paused' => 'Paused',
        'ended' => 'Ended',
        'declined' => 'Declined',
        _ => status,
      };

  String get levelLabel => switch (sharingLevel) {
        0 => 'Progress',
        1 => 'Weekly summary',
        2 => 'Purpose totals',
        _ => 'Level $sharingLevel',
      };

  factory Partnership.fromJson(Map<String, dynamic> j) {
    final snap = j['snapshot'];
    return Partnership(
      id: j['id'] as String,
      status: j['status'] as String? ?? 'pending',
      sharingLevel: (j['sharing_level'] as num?)?.toInt() ?? 0,
      inviteCode: j['invite_code'] as String? ?? '',
      inviteLink: j['invite_link'] as String? ?? '',
      inviteEmail: j['invite_email'] as String?,
      peerName: j['peer_name'] as String? ?? 'Partner',
      peerEmail: j['peer_email'] as String?,
      role: j['role'] as String? ?? 'inviter',
      snapshot: snap is Map<String, dynamic>
          ? PartnerSnapshot.fromJson(snap)
          : (snap is Map
              ? PartnerSnapshot.fromJson(Map<String, dynamic>.from(snap))
              : null),
      expiresAt: j['expires_at']?.toString(),
      acceptedAt: j['accepted_at']?.toString(),
    );
  }

  Map<String, Object?> toCacheMap() => {
        'id': id,
        'status': status,
        'sharing_level': sharingLevel,
        'invite_code': inviteCode,
        'invite_link': inviteLink,
        'invite_email': inviteEmail,
        'peer_name': peerName,
        'peer_email': peerEmail,
        'role': role,
        'snapshot_json':
            snapshot == null ? null : jsonEncode(snapshot!.toJson()),
        'expires_at': expiresAt,
        'accepted_at': acceptedAt,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      };

  factory Partnership.fromCache(Map<String, Object?> m) {
    PartnerSnapshot? snap;
    final raw = m['snapshot_json'] as String?;
    if (raw != null && raw.isNotEmpty) {
      try {
        snap = PartnerSnapshot.fromJson(
            jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
    return Partnership(
      id: m['id'] as String,
      status: m['status'] as String,
      sharingLevel: (m['sharing_level'] as num).toInt(),
      inviteCode: m['invite_code'] as String? ?? '',
      inviteLink: m['invite_link'] as String? ?? '',
      inviteEmail: m['invite_email'] as String?,
      peerName: m['peer_name'] as String? ?? 'Partner',
      peerEmail: m['peer_email'] as String?,
      role: m['role'] as String? ?? 'inviter',
      snapshot: snap,
      expiresAt: m['expires_at'] as String?,
      acceptedAt: m['accepted_at'] as String?,
    );
  }
}

class PartnerReaction {
  final String id;
  final String partnershipId;
  final String kind;
  final String bodyKey;
  final String createdAt;

  const PartnerReaction({
    required this.id,
    required this.partnershipId,
    required this.kind,
    required this.bodyKey,
    required this.createdAt,
  });

  factory PartnerReaction.fromJson(Map<String, dynamic> j) => PartnerReaction(
        id: j['id'] as String,
        partnershipId: j['partnership_id'] as String,
        kind: j['kind'] as String,
        bodyKey: j['body_key'] as String? ?? '',
        createdAt: j['created_at']?.toString() ?? '',
      );

  String get message =>
      kind == 'nudge' ? nudgeFixedCopy : cheerFixedCopy;
}

class PartnersApiException implements Exception {
  final String message;
  final int? status;
  PartnersApiException(this.message, {this.status});
  @override
  String toString() => message;
}

class InviteResult {
  final Partnership partnership;
  final bool emailSent;
  final String? emailError;
  const InviteResult({
    required this.partnership,
    this.emailSent = false,
    this.emailError,
  });
}

/// Accept raw code or a pasted `.../join/p/{code}` link.
String parsePartnerInviteInput(String raw) {
  final t = raw.trim();
  final m = RegExp(r'/join/p/([A-Za-z0-9]+)').firstMatch(t);
  if (m != null) return m.group(1)!;
  return t.split(RegExp(r'\s+')).first;
}

class PartnersApi {
  final Store store;
  PartnersApi(this.store);

  Future<(String base, String token)> _creds() async {
    final session = await loadSession(store);
    if (session == null) {
      throw PartnersApiException('Sign in to use Partners.');
    }
    return (normalizeServerUrl(session.url), session.token);
  }

  Future<Map<String, dynamic>> _json(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final (base, token) = await _creds();
    final uri = Uri.parse('$base$path');
    late http.Response res;
    final headers = {
      'authorization': 'Bearer $token',
      'content-type': 'application/json',
    };
    try {
      res = switch (method) {
        'GET' => await http.get(uri, headers: headers).timeout(const Duration(seconds: 15)),
        'POST' => await http
            .post(uri, headers: headers, body: jsonEncode(body ?? {}))
            .timeout(const Duration(seconds: 15)),
        'PATCH' => await http
            .patch(uri, headers: headers, body: jsonEncode(body ?? {}))
            .timeout(const Duration(seconds: 15)),
        _ => throw PartnersApiException('Bad method'),
      };
    } catch (e) {
      if (e is PartnersApiException) rethrow;
      throw PartnersApiException('Could not reach the server. Try again online.');
    }
    Map<String, dynamic> parsed = {};
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) parsed = decoded;
    } catch (_) {}
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw PartnersApiException(
        parsed['error'] as String? ?? 'Request failed (${res.statusCode})',
        status: res.statusCode,
      );
    }
    return parsed;
  }

  Future<List<Partnership>> list() async {
    final j = await _json('GET', '/partners');
    final raw = j['partners'] as List? ?? const [];
    final list = [
      for (final e in raw)
        Partnership.fromJson(Map<String, dynamic>.from(e as Map)),
    ];
    await store.replacePartnershipCache([for (final p in list) p.toCacheMap()]);
    return list;
  }

  Future<List<Partnership>> cachedOrFetch() async {
    try {
      return await list();
    } catch (_) {
      final rows = await store.partnershipCacheRows();
      return [for (final r in rows) Partnership.fromCache(r)];
    }
  }

  Future<InviteResult> invite({String? email, int level = 0}) async {
    final j = await _json('POST', '/partners/invite', body: {
      if (email != null && email.trim().isNotEmpty)
        'email': email.trim().toLowerCase(),
      'level': level,
    });
    return InviteResult(
      partnership: Partnership.fromJson(
          Map<String, dynamic>.from(j['partnership'] as Map)),
      emailSent: j['email_sent'] == true,
      emailError: j['email_error'] as String?,
    );
  }

  Future<void> revokeInvite(String partnershipId) async {
    await decline(partnershipId: partnershipId);
  }

  Future<Partnership> accept(String code, {int? level}) async {
    final j = await _json('POST', '/partners/accept', body: {
      'code': code.trim(),
      if (level != null) 'level': level,
    });
    return Partnership.fromJson(
        Map<String, dynamic>.from(j['partnership'] as Map));
  }

  Future<void> decline({String? code, String? partnershipId}) async {
    await _json('POST', '/partners/decline', body: {
      if (code != null) 'code': code,
      if (partnershipId != null) 'partnership_id': partnershipId,
    });
  }

  Future<Partnership> patch(
    String id, {
    int? sharingLevel,
    String? status,
  }) async {
    final j = await _json('PATCH', '/partners/$id', body: {
      if (sharingLevel != null) 'sharing_level': sharingLevel,
      if (status != null) 'status': status,
    });
    return Partnership.fromJson(
        Map<String, dynamic>.from(j['partnership'] as Map));
  }

  Future<void> pushSnapshot(String id, PartnerSnapshot snap) async {
    await _json('POST', '/partners/$id/snapshot', body: {
      'snapshot': snap.toJson(),
    });
  }

  Future<void> cheer(String id) async {
    await _json('POST', '/partners/$id/cheer', body: {});
  }

  Future<void> nudge(String id) async {
    await _json('POST', '/partners/$id/nudge', body: {});
  }

  Future<List<PartnerReaction>> inbox({String? since}) async {
    final q = since == null || since.isEmpty
        ? '/partners/inbox'
        : '/partners/inbox?since=${Uri.encodeQueryComponent(since)}';
    final j = await _json('GET', q);
    final raw = j['items'] as List? ?? const [];
    return [
      for (final e in raw)
        PartnerReaction.fromJson(Map<String, dynamic>.from(e as Map)),
    ];
  }

  Future<Map<String, dynamic>> sharing() async {
    return _json('GET', '/partners/sharing');
  }
}

/// Build a privacy-safe snapshot from local goals / wins / spend.
Future<PartnerSnapshot> buildPartnerSnapshot(
  Store store,
  List<Tx> txs,
  List<Goal> goals,
  Map<String, int> contributed, {
  int level = 2,
}) async {
  Goal? main;
  for (final g in goals) {
    if (g.isMain && !g.closed) {
      main = g;
      break;
    }
  }
  if (main == null) {
    for (final g in goals) {
      if (!g.closed) {
        main = g;
        break;
      }
    }
  }

  final streak = await refreshStreak(store);
  final ach = await store.achievements();
  String? band;
  Map<String, int>? purposeTotals;

  if (level >= 1) {
    final essentials = await essentialPurposes(store);
    final week = DateSpan.forPreset(PeriodPreset.week);
    var flex = 0;
    for (final t in txs) {
      if (!_inSpan(t.time, week)) continue;
      final isSpend = t.type == TxType.expense || t.type == TxType.withdrawal;
      if (!isSpend) continue;
      if (essentials.contains(t.category)) continue;
      flex += t.amount + t.fee;
    }
    final samples = <int>[];
    for (var w = 1; w <= 4; w++) {
      final past = DateSpan(
        start: week.start.subtract(Duration(days: 7 * w)),
        end: week.end.subtract(Duration(days: 7 * w)),
        preset: PeriodPreset.custom,
      );
      var s = 0;
      var any = false;
      for (final t in txs) {
        if (!_inSpan(t.time, past)) continue;
        any = true;
        final isSpend = t.type == TxType.expense || t.type == TxType.withdrawal;
        if (!isSpend) continue;
        if (essentials.contains(t.category)) continue;
        s += t.amount + t.fee;
      }
      if (any) samples.add(s);
    }
    final med = medianInt(samples);
    if (med != null && samples.length >= 3) {
      final lo = (med * 0.9).round();
      final hi = (med * 1.1).round();
      if (flex < lo) {
        band = 'below';
      } else if (flex > hi) {
        band = 'above';
      } else {
        band = 'near';
      }
    }
  }

  if (level >= 2) {
    final week = DateSpan.forPreset(PeriodPreset.week);
    final r = analyse(txs, week, const {}, periodLabel: 'week');
    purposeTotals = {
      for (final e in r.byCategory.entries)
        e.key: (e.value / 10000).round() * 10000,
    };
  }

  final pct = main == null
      ? null
      : main.progressOf(contributed[main.id] ?? 0) * 100;

  return PartnerSnapshot(
    goalName: main?.name,
    goalPct: pct,
    streakWeeks: streak.current,
    badges: ach.map((a) => a.badgeKey).toList(),
    weeklyBand: band,
    purposeTotals: purposeTotals,
  );
}

bool _inSpan(DateTime t, DateSpan span) =>
    !t.isBefore(span.start) && t.isBefore(span.end);

/// Push snapshots for all active partnerships (best-effort).
Future<void> syncPartnerSnapshots(
  Store store,
  List<Tx> txs,
  List<Goal> goals,
  Map<String, int> contributed,
) async {
  final session = await loadSession(store);
  if (session == null) return;
  final api = PartnersApi(store);
  List<Partnership> list;
  try {
    list = await api.list();
  } catch (_) {
    return;
  }
  final active = list.where((p) => p.isActive || p.isPaused);
  if (active.isEmpty) return;
  final snap = await buildPartnerSnapshot(
    store,
    txs,
    goals,
    contributed,
    level: 2,
  );
  for (final p in active) {
    try {
      await api.pushSnapshot(p.id, snap);
    } catch (_) {}
  }
}

/// Pull inbox reactions and notify for new ones.
Future<int> syncPartnerInbox(Store store) async {
  final session = await loadSession(store);
  if (session == null) return 0;
  final api = PartnersApi(store);
  final since = await store.get('partners_inbox_since') ?? '';
  List<PartnerReaction> items;
  try {
    items = await api.inbox(since: since.isEmpty ? null : since);
  } catch (_) {
    return 0;
  }
  if (items.isEmpty) return 0;
  await store.upsertPartnerReactionCache([
    for (final i in items)
      {
        'id': i.id,
        'partnership_id': i.partnershipId,
        'kind': i.kind,
        'body_key': i.bodyKey,
        'created_at': i.createdAt,
        'seen': 0,
      },
  ]);
  final last = items.last.createdAt;
  if (last.isNotEmpty) await store.set('partners_inbox_since', last);
  return items.length;
}
