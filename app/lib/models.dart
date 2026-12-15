/// How a transaction affects your money.
/// `transfer` moves your own money (M-Shwari, KCB M-PESA), so it is neither
/// income nor spending. `withdrawal` leaves M-PESA as cash and counts as spending.
enum TxType { income, expense, withdrawal, transfer }

/// Budget window used when setting and checking limits.
enum BudgetPeriod { week, month }

class Tx {
  final String id; // M-PESA code, or M-... for manual entries
  final TxType type;
  final int amount; // cents
  final int fee; // cents
  final int? balance; // cents
  final String party;
  final String category;
  final DateTime time;
  final int updatedAt; // ms since epoch, newest edit wins on sync
  final bool needsReview; // true until the user confirms a category

  const Tx({
    required this.id,
    required this.type,
    required this.amount,
    this.fee = 0,
    this.balance,
    required this.party,
    required this.category,
    required this.time,
    required this.updatedAt,
    this.needsReview = false,
  });

  Tx copyWith({String? category, int? updatedAt, bool? needsReview}) => Tx(
        id: id,
        type: type,
        amount: amount,
        fee: fee,
        balance: balance,
        party: party,
        category: category ?? this.category,
        time: time,
        updatedAt: updatedAt ?? this.updatedAt,
        needsReview: needsReview ?? this.needsReview,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'type': type.name,
        'amount': amount,
        'fee': fee,
        'balance': balance,
        'party': party,
        'category': category,
        'time': time.millisecondsSinceEpoch,
        'updated_at': updatedAt,
        'needs_review': needsReview ? 1 : 0,
      };

  factory Tx.fromMap(Map<String, Object?> m) => Tx(
        id: m['id'] as String,
        type: TxType.values.byName(m['type'] as String),
        amount: (m['amount'] as num).toInt(),
        fee: (m['fee'] as num).toInt(),
        balance: (m['balance'] as num?)?.toInt(),
        party: m['party'] as String,
        category: m['category'] as String,
        time: DateTime.fromMillisecondsSinceEpoch((m['time'] as num).toInt()),
        updatedAt: (m['updated_at'] as num).toInt(),
        needsReview: ((m['needs_review'] as num?)?.toInt() ?? 0) == 1,
      );
}

class Budget {
  final String category;
  final BudgetPeriod period;
  final int amount; // cents

  const Budget({
    required this.category,
    required this.period,
    required this.amount,
  });
}

/// Preset or custom viewing window for the dashboard and history.
enum PeriodPreset { today, week, month, custom }

class DateSpan {
  final DateTime start; // inclusive
  final DateTime end; // exclusive
  final PeriodPreset preset;

  const DateSpan({required this.start, required this.end, required this.preset});

  Duration get length => end.difference(start);

  DateSpan get previous {
    final d = length;
    return DateSpan(start: start.subtract(d), end: start, preset: PeriodPreset.custom);
  }

  static DateSpan forPreset(PeriodPreset preset, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    switch (preset) {
      case PeriodPreset.today:
        return DateSpan(
          start: today,
          end: today.add(const Duration(days: 1)),
          preset: PeriodPreset.today,
        );
      case PeriodPreset.week:
        final weekday = today.weekday; // Mon=1
        final start = today.subtract(Duration(days: weekday - 1));
        return DateSpan(
          start: start,
          end: start.add(const Duration(days: 7)),
          preset: PeriodPreset.week,
        );
      case PeriodPreset.month:
        final start = DateTime(n.year, n.month);
        return DateSpan(
          start: start,
          end: DateTime(n.year, n.month + 1),
          preset: PeriodPreset.month,
        );
      case PeriodPreset.custom:
        return DateSpan(
          start: today.subtract(const Duration(days: 6)),
          end: today.add(const Duration(days: 1)),
          preset: PeriodPreset.custom,
        );
    }
  }

  String get label {
    String d(DateTime t) => '${t.day}/${t.month}/${t.year}';
    return switch (preset) {
      PeriodPreset.today => 'Today',
      PeriodPreset.week => 'This week',
      PeriodPreset.month => 'This month',
      PeriodPreset.custom => '${d(start)} – ${d(end.subtract(const Duration(days: 1)))}',
    };
  }
}

/// How a goal accumulates progress (does not move money).
enum GoalSource { savings, payee, manual }

enum GoalContributionKind { auto, manual, smsMatch }

class Goal {
  final String id;
  final String name;
  final int targetCents;
  final int? dueMs;
  final GoalSource source;
  final String? payee;
  final bool isMain;
  final bool closed;
  final int createdAt;
  final int updatedAt;

  const Goal({
    required this.id,
    required this.name,
    required this.targetCents,
    this.dueMs,
    required this.source,
    this.payee,
    this.isMain = false,
    this.closed = false,
    required this.createdAt,
    required this.updatedAt,
  });

  double progressOf(int contributedCents) =>
      targetCents <= 0 ? 0 : (contributedCents / targetCents).clamp(0.0, 1.0);

  Goal copyWith({
    String? name,
    int? targetCents,
    int? dueMs,
    bool clearDue = false,
    GoalSource? source,
    String? payee,
    bool clearPayee = false,
    bool? isMain,
    bool? closed,
    int? updatedAt,
  }) =>
      Goal(
        id: id,
        name: name ?? this.name,
        targetCents: targetCents ?? this.targetCents,
        dueMs: clearDue ? null : (dueMs ?? this.dueMs),
        source: source ?? this.source,
        payee: clearPayee ? null : (payee ?? this.payee),
        isMain: isMain ?? this.isMain,
        closed: closed ?? this.closed,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'target_cents': targetCents,
        'due_ms': dueMs,
        'source': source.name,
        'payee': payee,
        'is_main': isMain ? 1 : 0,
        'closed': closed ? 1 : 0,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory Goal.fromMap(Map<String, Object?> m) => Goal(
        id: m['id'] as String,
        name: m['name'] as String,
        targetCents: (m['target_cents'] as num).toInt(),
        dueMs: (m['due_ms'] as num?)?.toInt(),
        source: GoalSource.values.byName(m['source'] as String),
        payee: m['payee'] as String?,
        isMain: ((m['is_main'] as num?)?.toInt() ?? 0) == 1,
        closed: ((m['closed'] as num?)?.toInt() ?? 0) == 1,
        createdAt: (m['created_at'] as num).toInt(),
        updatedAt: (m['updated_at'] as num).toInt(),
      );
}

class GoalContribution {
  final String id;
  final String goalId;
  final int amountCents;
  final int timeMs;
  final GoalContributionKind kind;
  final String? txId;
  final String? note;

  const GoalContribution({
    required this.id,
    required this.goalId,
    required this.amountCents,
    required this.timeMs,
    required this.kind,
    this.txId,
    this.note,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'goal_id': goalId,
        'amount_cents': amountCents,
        'time_ms': timeMs,
        'kind': kind == GoalContributionKind.smsMatch ? 'sms_match' : kind.name,
        'tx_id': txId,
        'note': note,
      };

  factory GoalContribution.fromMap(Map<String, Object?> m) {
    final raw = m['kind'] as String;
    final kind = raw == 'sms_match'
        ? GoalContributionKind.smsMatch
        : GoalContributionKind.values.byName(raw);
    return GoalContribution(
      id: m['id'] as String,
      goalId: m['goal_id'] as String,
      amountCents: (m['amount_cents'] as num).toInt(),
      timeMs: (m['time_ms'] as num).toInt(),
      kind: kind,
      txId: m['tx_id'] as String?,
      note: m['note'] as String?,
    );
  }
}

class WinEvent {
  final String id;
  final String type;
  final String dayKey;
  final String? metaJson;
  final bool dismissed;
  final int createdAt;

  const WinEvent({
    required this.id,
    required this.type,
    required this.dayKey,
    this.metaJson,
    this.dismissed = false,
    required this.createdAt,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'type': type,
        'day_key': dayKey,
        'meta_json': metaJson,
        'dismissed': dismissed ? 1 : 0,
        'created_at': createdAt,
      };

  factory WinEvent.fromMap(Map<String, Object?> m) => WinEvent(
        id: m['id'] as String,
        type: m['type'] as String,
        dayKey: m['day_key'] as String,
        metaJson: m['meta_json'] as String?,
        dismissed: ((m['dismissed'] as num?)?.toInt() ?? 0) == 1,
        createdAt: (m['created_at'] as num).toInt(),
      );
}

class Achievement {
  final String id;
  final String badgeKey;
  final int unlockedAt;

  const Achievement({
    required this.id,
    required this.badgeKey,
    required this.unlockedAt,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'badge_key': badgeKey,
        'unlocked_at': unlockedAt,
      };

  factory Achievement.fromMap(Map<String, Object?> m) => Achievement(
        id: m['id'] as String,
        badgeKey: m['badge_key'] as String,
        unlockedAt: (m['unlocked_at'] as num).toInt(),
      );
}
