import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth.dart';
import 'db.dart';

class RoomsApiException implements Exception {
  final String message;
  final int? status;
  RoomsApiException(this.message, {this.status});
  @override
  String toString() => message;
}

String parseRoomInviteInput(String raw) {
  final t = raw.trim();
  final m = RegExp(r'/join/r/([A-Za-z0-9]+)').firstMatch(t);
  if (m != null) return m.group(1)!;
  return t.split(RegExp(r'\s+')).first;
}

class Room {
  final String id;
  final String name;
  final String visibility;
  final int targetCents;
  final String? dueAt;
  final String destinationText;
  final int? agreedCents;
  final String frequency;
  final String inviteCode;
  final String inviteLink;
  final String ownerId;
  final String status;
  final int memberCount;
  final int totalCents;
  final String? myRole;
  final bool showAmounts;
  final bool appearInRankings;
  final bool isMember;
  final List<RoomMember> members;

  const Room({
    required this.id,
    required this.name,
    required this.visibility,
    required this.targetCents,
    this.dueAt,
    this.destinationText = '',
    this.agreedCents,
    this.frequency = 'week',
    required this.inviteCode,
    required this.inviteLink,
    required this.ownerId,
    required this.status,
    this.memberCount = 0,
    this.totalCents = 0,
    this.myRole,
    this.showAmounts = true,
    this.appearInRankings = true,
    this.isMember = false,
    this.members = const [],
  });

  bool get isPublic => visibility == 'public';
  bool get isOwner => myRole == 'owner';
  bool get canModerate => myRole == 'owner' || myRole == 'admin';
  double get progress =>
      targetCents <= 0 ? 0 : (totalCents / targetCents).clamp(0.0, 1.5);

  factory Room.fromJson(Map<String, dynamic> j) {
    final membersRaw = j['members'] as List? ?? const [];
    return Room(
      id: j['id'] as String,
      name: j['name'] as String? ?? 'Room',
      visibility: j['visibility'] as String? ?? 'private',
      targetCents: (j['target_cents'] as num?)?.toInt() ?? 0,
      dueAt: j['due_at']?.toString(),
      destinationText: j['destination_text'] as String? ?? '',
      agreedCents: (j['agreed_cents'] as num?)?.toInt(),
      frequency: j['frequency'] as String? ?? 'week',
      inviteCode: j['invite_code'] as String? ?? '',
      inviteLink: j['invite_link'] as String? ?? '',
      ownerId: j['owner_id'] as String? ?? '',
      status: j['status'] as String? ?? 'open',
      memberCount: (j['member_count'] as num?)?.toInt() ?? 0,
      totalCents: (j['total_cents'] as num?)?.toInt() ?? 0,
      myRole: j['my_role'] as String?,
      showAmounts: j['show_amounts'] != false,
      appearInRankings: j['appear_in_rankings'] != false,
      isMember: j['is_member'] == true || j['my_role'] != null,
      members: [
        for (final e in membersRaw)
          RoomMember.fromJson(Map<String, dynamic>.from(e as Map)),
      ],
    );
  }

  Map<String, Object?> toCacheMap() => {
        'id': id,
        'name': name,
        'visibility': visibility,
        'target_cents': targetCents,
        'total_cents': totalCents,
        'member_count': memberCount,
        'invite_code': inviteCode,
        'invite_link': inviteLink,
        'my_role': myRole,
        'status': status,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      };

  factory Room.fromCache(Map<String, Object?> m) => Room(
        id: m['id'] as String,
        name: m['name'] as String? ?? 'Room',
        visibility: m['visibility'] as String? ?? 'private',
        targetCents: (m['target_cents'] as int?) ?? 0,
        totalCents: (m['total_cents'] as int?) ?? 0,
        memberCount: (m['member_count'] as int?) ?? 0,
        inviteCode: m['invite_code'] as String? ?? '',
        inviteLink: m['invite_link'] as String? ?? '',
        ownerId: '',
        status: m['status'] as String? ?? 'open',
        myRole: m['my_role'] as String?,
        isMember: true,
      );
}

class RoomMember {
  final String userId;
  final String role;
  final String displayName;
  final bool appearInRankings;
  final bool showAmounts;

  const RoomMember({
    required this.userId,
    required this.role,
    required this.displayName,
    this.appearInRankings = true,
    this.showAmounts = true,
  });

  factory RoomMember.fromJson(Map<String, dynamic> j) => RoomMember(
        userId: j['user_id'] as String,
        role: j['role'] as String? ?? 'member',
        displayName: j['display_name'] as String? ?? 'Member',
        appearInRankings: j['appear_in_rankings'] != false,
        showAmounts: j['show_amounts'] != false,
      );
}

class RoomContribution {
  final String id;
  final String userId;
  final String displayName;
  final int? amountCents;
  final int timeMs;
  final String status;

  const RoomContribution({
    required this.id,
    required this.userId,
    required this.displayName,
    this.amountCents,
    required this.timeMs,
    required this.status,
  });

  factory RoomContribution.fromJson(Map<String, dynamic> j) => RoomContribution(
        id: j['id'] as String,
        userId: j['user_id'] as String,
        displayName: j['display_name'] as String? ?? 'Member',
        amountCents: (j['amount_cents'] as num?)?.toInt(),
        timeMs: (j['time_ms'] as num?)?.toInt() ?? 0,
        status: j['status'] as String? ?? 'self_reported',
      );
}

class RoomMessage {
  final String id;
  final String userId;
  final String displayName;
  final String body;
  final String createdAt;
  final bool isMe;

  const RoomMessage({
    required this.id,
    required this.userId,
    required this.displayName,
    required this.body,
    required this.createdAt,
    this.isMe = false,
  });

  factory RoomMessage.fromJson(Map<String, dynamic> j) => RoomMessage(
        id: j['id'] as String,
        userId: j['user_id'] as String,
        displayName: j['display_name'] as String? ?? 'Member',
        body: j['body'] as String? ?? '',
        createdAt: j['created_at']?.toString() ?? '',
        isMe: j['is_me'] == true,
      );
}

class LeaderboardEntry {
  final String userId;
  final String displayName;
  final bool hidden;
  final int rank;
  final int score;
  final String? title;
  final bool isMe;

  const LeaderboardEntry({
    required this.userId,
    required this.displayName,
    required this.rank,
    required this.score,
    this.hidden = false,
    this.title,
    this.isMe = false,
  });

  factory LeaderboardEntry.fromJson(Map<String, dynamic> j) => LeaderboardEntry(
        userId: j['user_id'] as String,
        displayName: j['display_name'] as String? ?? 'Member',
        hidden: j['hidden'] == true,
        rank: (j['rank'] as num?)?.toInt() ?? 0,
        score: (j['score'] as num?)?.toInt() ?? 0,
        title: j['title'] as String?,
        isMe: j['is_me'] == true,
      );
}

class RoomsApi {
  final Store store;
  RoomsApi(this.store);

  Future<(String base, String token)> _creds() async {
    final session = await loadSession(store);
    if (session == null) {
      throw RoomsApiException('Sign in to use Rooms.');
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
        'DELETE' => await http
            .delete(uri, headers: headers)
            .timeout(const Duration(seconds: 15)),
        _ => throw RoomsApiException('Bad method'),
      };
    } catch (e) {
      if (e is RoomsApiException) rethrow;
      throw RoomsApiException('Could not reach the server. Try again online.');
    }
    Map<String, dynamic> parsed = {};
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) parsed = decoded;
    } catch (_) {}
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw RoomsApiException(
        parsed['error'] as String? ?? 'Request failed (${res.statusCode})',
        status: res.statusCode,
      );
    }
    return parsed;
  }

  Future<List<Room>> mine() async {
    final j = await _json('GET', '/rooms');
    final list = [
      for (final e in (j['rooms'] as List? ?? const []))
        Room.fromJson(Map<String, dynamic>.from(e as Map)),
    ];
    await store.replaceRoomCache([for (final r in list) r.toCacheMap()]);
    return list;
  }

  Future<List<Room>> cachedOrMine() async {
    try {
      return await mine();
    } catch (_) {
      final rows = await store.roomCacheRows();
      return [for (final r in rows) Room.fromCache(r)];
    }
  }

  Future<List<Room>> browsePublic() async {
    final j = await _json('GET', '/rooms/public');
    return [
      for (final e in (j['rooms'] as List? ?? const []))
        Room.fromJson(Map<String, dynamic>.from(e as Map)),
    ];
  }

  Future<Room> create({
    required String name,
    required int targetCents,
    required String visibility,
    String destinationText = '',
    int? agreedCents,
    String frequency = 'week',
    String? dueAt,
    String? inviteEmail,
  }) async {
    final j = await _json('POST', '/rooms', body: {
      'name': name,
      'target_cents': targetCents,
      'visibility': visibility,
      'destination_text': destinationText,
      if (agreedCents != null) 'agreed_cents': agreedCents,
      'frequency': frequency,
      if (dueAt != null) 'due_at': dueAt,
      if (inviteEmail != null) 'invite_email': inviteEmail,
    });
    return Room.fromJson(Map<String, dynamic>.from(j['room'] as Map));
  }

  Future<Room> join({String? code, String? roomId}) async {
    final j = await _json('POST', '/rooms/join', body: {
      if (code != null) 'code': code,
      if (roomId != null) 'room_id': roomId,
    });
    return Room.fromJson(Map<String, dynamic>.from(j['room'] as Map));
  }

  Future<Room> get(String id) async {
    final j = await _json('GET', '/rooms/$id');
    return Room.fromJson(Map<String, dynamic>.from(j['room'] as Map));
  }

  Future<Room> patch(
    String id, {
    bool? showAmounts,
    bool? appearInRankings,
    String? status,
  }) async {
    final j = await _json('PATCH', '/rooms/$id', body: {
      if (showAmounts != null) 'show_amounts': showAmounts,
      if (appearInRankings != null) 'appear_in_rankings': appearInRankings,
      if (status != null) 'status': status,
    });
    return Room.fromJson(Map<String, dynamic>.from(j['room'] as Map));
  }

  Future<void> leave(String id) async {
    await _json('POST', '/rooms/$id/leave', body: {});
  }

  Future<List<RoomContribution>> contributions(String id) async {
    final j = await _json('GET', '/rooms/$id/contributions');
    return [
      for (final e in (j['contributions'] as List? ?? const []))
        RoomContribution.fromJson(Map<String, dynamic>.from(e as Map)),
    ];
  }

  Future<RoomContribution> addContribution(String id, int amountCents) async {
    final j = await _json('POST', '/rooms/$id/contributions', body: {
      'amount_cents': amountCents,
    });
    return RoomContribution.fromJson(
        Map<String, dynamic>.from(j['contribution'] as Map));
  }

  Future<void> confirmContribution(String roomId, String contribId) async {
    await _json('POST', '/rooms/$roomId/contributions/$contribId/confirm',
        body: {});
  }

  Future<List<LeaderboardEntry>> leaderboard(String id, {String board = 'consistency'}) async {
    final j = await _json('GET', '/rooms/$id/leaderboard?board=$board');
    return [
      for (final e in (j['entries'] as List? ?? const []))
        LeaderboardEntry.fromJson(Map<String, dynamic>.from(e as Map)),
    ];
  }

  Future<List<RoomMessage>> messages(String id, {String? since}) async {
    final q = since == null || since.isEmpty
        ? '/rooms/$id/messages'
        : '/rooms/$id/messages?since=${Uri.encodeQueryComponent(since)}';
    final j = await _json('GET', q);
    return [
      for (final e in (j['messages'] as List? ?? const []))
        RoomMessage.fromJson(Map<String, dynamic>.from(e as Map)),
    ];
  }

  Future<RoomMessage> sendMessage(String id, String body) async {
    final j = await _json('POST', '/rooms/$id/messages', body: {'body': body});
    return RoomMessage.fromJson(Map<String, dynamic>.from(j['message'] as Map));
  }

  Future<void> deleteMessage(String roomId, String messageId) async {
    await _json('DELETE', '/rooms/$roomId/messages/$messageId');
  }
}
