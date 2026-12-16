import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'db.dart';
import 'insights.dart';
import 'models.dart';
import 'party_memory.dart';
import 'theme.dart';

/// Default essential purposes (flexible = everything else).
const defaultEssentialPurposes = {
  'Bills',
  'Transport',
  'Health',
  'Education',
  'Fees',
  'Airtime & Data',
};

const badgeCatalog = <String, (String, String, IconData)>{
  'first_goal': ('First goal', 'Created your first goal', Icons.flag_rounded),
  'streak_4': ('4-week streak', 'Kept a 4-week win streak', Icons.local_fire_department_rounded),
  'under_budget': ('Under budget', 'Finished a week under budget', Icons.savings_rounded),
  'wins_10': ('10 wins', 'Logged 10 daily wins', Icons.emoji_events_rounded),
  'room_starter': ('Room starter', 'Created or joined a savings room', Icons.groups_2_rounded),
};

String dayKeyOf(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

DateTime mondayOf(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return day.subtract(Duration(days: day.weekday - 1));
}

String weekKeyOf(DateTime d) => dayKeyOf(mondayOf(d));

Future<Set<String>> essentialPurposes(Store store) async {
  final raw = await store.get('essential_purposes');
  if (raw == null || raw.isEmpty) return {...defaultEssentialPurposes};
  try {
    final list = (jsonDecode(raw) as List).cast<String>();
    return list.toSet();
  } catch (_) {
    return {...defaultEssentialPurposes};
  }
}

int flexibleSpendOnDay(List<Tx> txs, DateTime day, Set<String> essentials) {
  final start = DateTime(day.year, day.month, day.day);
  final end = start.add(const Duration(days: 1));
  var sum = 0;
  for (final t in txs) {
    if (t.time.isBefore(start) || !t.time.isBefore(end)) continue;
    final isSpend = t.type == TxType.expense || t.type == TxType.withdrawal;
    if (!isSpend) continue;
    if (essentials.contains(t.category)) continue;
    sum += t.amount + t.fee;
  }
  return sum;
}

/// Median of [values]; empty → null.
int? medianInt(List<int> values) {
  if (values.isEmpty) return null;
  final sorted = [...values]..sort();
  final mid = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[mid];
  return ((sorted[mid - 1] + sorted[mid]) / 2).round();
}

/// Today’s win: flexible spend today &lt; median of last 4 same weekdays (≥3 samples).
Future<WinEvent?> evaluateTodaysWin(Store store, List<Tx> txs, {DateTime? now}) async {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final key = dayKeyOf(today);
  final existing = await store.winEvents(type: 'todays_win', dayKey: key);
  if (existing.isNotEmpty) return existing.first;

  final essentials = await essentialPurposes(store);
  final samples = <int>[];
  for (var w = 1; w <= 4; w++) {
    final past = today.subtract(Duration(days: 7 * w));
    // Only count weekdays that had any spend activity or at least look back with data.
    final spend = flexibleSpendOnDay(txs, past, essentials);
    // Include the weekday sample if there is any tx that day (spend or income).
    final hadActivity = txs.any((t) {
      final d = DateTime(t.time.year, t.time.month, t.time.day);
      return d == past;
    });
    if (hadActivity) samples.add(spend);
  }
  if (samples.length < 3) return null;

  final med = medianInt(samples);
  if (med == null) return null;
  final todayFlex = flexibleSpendOnDay(txs, today, essentials);
  if (todayFlex >= med) return null;

  final win = WinEvent(
    id: 'win-$key',
    type: 'todays_win',
    dayKey: key,
    metaJson: jsonEncode({
      'today': todayFlex,
      'median': med,
      'saved': med - todayFlex,
    }),
    createdAt: DateTime.now().millisecondsSinceEpoch,
  );
  await store.upsertWinEvent(win);
  await _afterWinLogged(store);
  return win;
}

Future<void> _afterWinLogged(Store store) async {
  await refreshStreak(store);
  final wins = await store.winEvents(type: 'todays_win');
  if (wins.length >= 10) await store.unlockBadge('wins_10');
}

/// Weekly streak: Mon–Sun weeks with ≥1 todays_win; 1 rest week / 8 weeks.
Future<({int current, int best, bool restAvailable})> refreshStreak(
  Store store, {
  DateTime? now,
}) async {
  final n = now ?? DateTime.now();
  final wins = await store.winEvents(type: 'todays_win');
  final winWeeks = <String>{};
  for (final w in wins) {
    final parts = w.dayKey.split('-');
    if (parts.length != 3) continue;
    final d = DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
    winWeeks.add(weekKeyOf(d));
  }

  final restUsedRaw = await store.get('streak_rest_used') ?? '0';
  final restUsed = int.tryParse(restUsedRaw) ?? 0;
  final bestRaw = await store.get('streak_best') ?? '0';
  var best = int.tryParse(bestRaw) ?? 0;

  // Walk back week by week from current week.
  var current = 0;
  var restAvailable = restUsed < 1; // 1 rest / rolling 8 — simplified: 1 total until reset every 8 weeks
  final windowStart = mondayOf(n).subtract(const Duration(days: 7 * 7));
  final restsInWindowRaw = await store.get('streak_rest_week_keys') ?? '[]';
  List<String> restKeys;
  try {
    restKeys = (jsonDecode(restsInWindowRaw) as List).cast<String>();
  } catch (_) {
    restKeys = [];
  }
  restKeys = restKeys.where((k) {
    final p = k.split('-');
    if (p.length != 3) return false;
    final d = DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
    return !d.isBefore(windowStart);
  }).toList();
  restAvailable = restKeys.isEmpty;

  var cursor = mondayOf(n);
  // If current week has a win, count forward; else if rest used this week, continue; else break after checking.
  for (var i = 0; i < 52; i++) {
    final wk = dayKeyOf(cursor);
    final hasWin = winWeeks.contains(wk);
    final isRest = restKeys.contains(wk);
    if (hasWin) {
      current++;
    } else if (isRest) {
      // Rest week does not break streak and does not increment.
    } else if (i == 0) {
      // Current week still in progress without a win — streak from prior weeks only.
    } else {
      break;
    }
    cursor = cursor.subtract(const Duration(days: 7));
    if (i == 0 && !hasWin && !isRest) {
      // don't count current empty week; continue to prior
      continue;
    }
    if (!hasWin && !isRest && i > 0) break;
  }

  // Recompute more carefully: count consecutive past weeks with win or rest.
  current = 0;
  cursor = mondayOf(n);
  final thisWeekHas = winWeeks.contains(dayKeyOf(cursor));
  if (!thisWeekHas) {
    cursor = cursor.subtract(const Duration(days: 7));
  }
  for (var i = 0; i < 52; i++) {
    final wk = dayKeyOf(cursor);
    if (winWeeks.contains(wk)) {
      current++;
    } else if (restKeys.contains(wk)) {
      // keep going
    } else {
      break;
    }
    cursor = cursor.subtract(const Duration(days: 7));
  }

  if (current > best) {
    best = current;
    await store.set('streak_best', '$best');
  }
  await store.set('streak_current', '$current');
  await store.set('streak_rest_week_keys', jsonEncode(restKeys));
  await store.set('streak_rest_used', '${restKeys.length}');

  if (current >= 4) await store.unlockBadge('streak_4');

  return (current: current, best: best, restAvailable: restAvailable);
}

Future<void> useRestWeek(Store store, {DateTime? now}) async {
  final n = now ?? DateTime.now();
  final wk = weekKeyOf(n);
  final raw = await store.get('streak_rest_week_keys') ?? '[]';
  List<String> keys;
  try {
    keys = (jsonDecode(raw) as List).cast<String>();
  } catch (_) {
    keys = [];
  }
  final windowStart = mondayOf(n).subtract(const Duration(days: 7 * 7));
  keys = keys.where((k) {
    final p = k.split('-');
    if (p.length != 3) return false;
    final d = DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
    return !d.isBefore(windowStart);
  }).toList();
  if (keys.isNotEmpty) return;
  if (!keys.contains(wk)) keys.add(wk);
  await store.set('streak_rest_week_keys', jsonEncode(keys));
  await store.set('streak_rest_used', '${keys.length}');
  await refreshStreak(store, now: n);
}

/// Auto-link Savings / payee txs into goal contributions; emit milestones.
Future<void> syncGoalProgress(Store store, List<Tx> txs) async {
  final goals = await store.goals();
  for (final g in goals) {
    if (g.source == GoalSource.manual) continue;
    for (final t in txs) {
      final isSpend = t.type == TxType.expense || t.type == TxType.withdrawal;
      // Savings goals track money tagged Savings (often transfers into savings).
      final match = switch (g.source) {
        GoalSource.savings =>
          t.category == 'Savings' &&
              (t.type == TxType.transfer || isSpend || t.type == TxType.income),
        GoalSource.payee =>
          g.payee != null &&
              partyKey(t.party) == partyKey(g.payee!) &&
              (isSpend || t.type == TxType.transfer),
        GoalSource.manual => false,
      };
      if (!match) continue;
      if (await store.hasContributionForTx(g.id, t.id)) continue;
      // Only count amounts after goal creation.
      if (t.time.millisecondsSinceEpoch < g.createdAt) continue;
      await store.addContribution(GoalContribution(
        id: 'gc-${g.id}-${t.id}',
        goalId: g.id,
        amountCents: t.amount,
        timeMs: t.time.millisecondsSinceEpoch,
        kind: GoalContributionKind.auto,
        txId: t.id,
        note: t.party,
      ));
    }
    await _checkMilestones(store, g);
  }
}

Future<void> _checkMilestones(Store store, Goal g) async {
  final cents = await store.contributedCents(g.id);
  final pct = g.progressOf(cents);
  for (final m in [25, 50, 75, 100]) {
    if (pct * 100 + 0.001 < m) continue;
    final key = 'milestone_${g.id}_$m';
    final existing = await store.winEvents(type: key);
    if (existing.isNotEmpty) continue;
    await store.upsertWinEvent(WinEvent(
      id: key,
      type: key,
      dayKey: dayKeyOf(DateTime.now()),
      metaJson: jsonEncode({'goal_id': g.id, 'pct': m, 'name': g.name}),
      createdAt: DateTime.now().millisecondsSinceEpoch,
    ));
  }
}

Future<void> evaluateUnderBudgetWeek(
  Store store,
  List<Tx> txs,
  Map<String, int> budgets, {
  DateTime? now,
}) async {
  if (budgets.isEmpty) return;
  final n = now ?? DateTime.now();
  final span = DateSpan.forPreset(PeriodPreset.week, now: n);
  // Only evaluate once the week has ended, or if we're past Sunday evening — for Phase 1, evaluate current completed prior week.
  final lastWeekEnd = span.start;
  final lastWeek = DateSpan(
    start: lastWeekEnd.subtract(const Duration(days: 7)),
    end: lastWeekEnd,
    preset: PeriodPreset.custom,
  );
  final key = 'under_budget_${dayKeyOf(lastWeek.start)}';
  final existing = await store.winEvents(type: 'under_budget', dayKey: dayKeyOf(lastWeek.start));
  if (existing.isNotEmpty) return;

  final r = analyse(txs, lastWeek, budgets, periodLabel: 'week');
  var allOk = true;
  var any = false;
  for (final e in budgets.entries) {
    any = true;
    final used = r.byCategory[e.key] ?? 0;
    if (used > e.value) {
      allOk = false;
      break;
    }
  }
  if (!any || !allOk) return;

  await store.upsertWinEvent(WinEvent(
    id: key,
    type: 'under_budget',
    dayKey: dayKeyOf(lastWeek.start),
    metaJson: jsonEncode({'week': dayKeyOf(lastWeek.start)}),
    createdAt: DateTime.now().millisecondsSinceEpoch,
  ));
  await store.unlockBadge('under_budget');
}

class StreakStrip extends StatelessWidget {
  final int current;
  final int best;
  final bool restAvailable;
  final VoidCallback? onRest;

  const StreakStrip({
    super.key,
    required this.current,
    required this.best,
    required this.restAvailable,
    this.onRest,
  });

  @override
  Widget build(BuildContext context) {
    return ElevateSurface(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.local_fire_department_rounded,
                color: PesaColors.amber, size: 22),
            const SizedBox(width: 8),
            Text('Weekly streak', style: elevateTitle(size: 15)),
            const Spacer(),
            Text('$current wk',
                style: elevateBody(
                    weight: FontWeight.w800, color: PesaColors.brand)),
          ]),
          const SizedBox(height: 8),
          Text(
            best > 0 ? 'Best streak: $best weeks' : 'Win a day to start your streak',
            style: elevateBody(size: 12, color: PesaColors.textMuted),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < 8; i++)
                Expanded(
                  child: Container(
                    height: 8,
                    margin: EdgeInsets.only(right: i == 7 ? 0 : 4),
                    decoration: BoxDecoration(
                      color: i < current
                          ? PesaColors.brand
                          : PesaColors.surface2,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
            ],
          ),
          if (restAvailable && onRest != null) ...[
            const SizedBox(height: 12),
            TextButton(
              onPressed: onRest,
              child: Text('Use rest week',
                  style: elevateBody(
                      size: 12,
                      weight: FontWeight.w700,
                      color: PesaColors.onCta)),
            ),
          ],
        ],
      ),
    );
  }
}

class BadgeGrid extends StatelessWidget {
  final Set<String> unlocked;
  const BadgeGrid({super.key, required this.unlocked});

  @override
  Widget build(BuildContext context) {
    final keys = badgeCatalog.keys.toList();
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final key in keys) _badgeTile(key),
      ],
    );
  }

  Widget _badgeTile(String key) {
    final meta = badgeCatalog[key]!;
    final locked = !unlocked.contains(key);
    final showLocked = !unlocked.contains(key);
    return SizedBox(
      width: 104,
      child: Opacity(
        opacity: showLocked ? 0.55 : 1,
        child: ElevateSurface(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
          child: Column(
            children: [
              Icon(
                showLocked ? Icons.lock_outline_rounded : meta.$3,
                color: showLocked ? PesaColors.textMuted : PesaColors.brand,
                size: 26,
              ),
              const SizedBox(height: 8),
              Text(
                meta.$1,
                textAlign: TextAlign.center,
                style: elevateBody(
                  size: ElevateType.labelSm,
                  weight: FontWeight.w700,
                  color: showLocked ? PesaColors.textMuted : PesaColors.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                locked ? 'Locked' : meta.$2,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: elevateBody(size: ElevateType.label, color: PesaColors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TodaysWinChip extends StatelessWidget {
  final WinEvent win;
  final VoidCallback? onTap;
  final VoidCallback? onDismiss;

  const TodaysWinChip({
    super.key,
    required this.win,
    this.onTap,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    if (win.dismissed) return const SizedBox.shrink();
    var savedLabel = 'Nice save today';
    try {
      final meta = jsonDecode(win.metaJson ?? '{}') as Map<String, dynamic>;
      final saved = (meta['saved'] as num?)?.toInt();
      if (saved != null && saved > 0) {
        savedLabel = 'Today’s win · ${ksh(saved)} under usual';
      }
    } catch (_) {}

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: PesaColors.emerald.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: PesaColors.emerald.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.celebration_rounded,
                  size: 16, color: PesaColors.emerald),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  savedLabel,
                  style: elevateBody(
                    size: 12,
                    weight: FontWeight.w700,
                    color: PesaColors.emerald,
                  ),
                ),
              ),
              if (onDismiss != null) ...[
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: onDismiss,
                  child: Icon(Icons.close, size: 14, color: PesaColors.emerald),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

double ringProgress(int contributed, int target) {
  if (target <= 0) return 0;
  return math.min(1.0, contributed / target);
}
