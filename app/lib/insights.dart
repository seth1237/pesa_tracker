import 'models.dart';

class DayFlow {
  final DateTime day;
  final int income;
  final int spent;
  const DayFlow(this.day, this.income, this.spent);
}

class Insights {
  int income = 0;
  int spent = 0; // includes fees
  int fees = 0;
  int previousIncome = 0;
  int previousSpent = 0;
  int? latestBalance;
  final byCategory = <String, int>{};
  final byParty = <String, int>{};
  final advice = <String>[];
  final byDay = <DayFlow>[];

  int get net => income - spent;

  int get spendChangePct {
    if (previousSpent <= 0) return 0;
    return ((spent - previousSpent) * 100 / previousSpent).round();
  }

  int get incomeChangePct {
    if (previousIncome <= 0) return 0;
    return ((income - previousIncome) * 100 / previousIncome).round();
  }
}

String ksh(int cents) {
  final s = (cents.abs() / 100).toStringAsFixed(0);
  final grouped = s.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  return '${cents < 0 ? '-' : ''}Ksh $grouped';
}

bool _inSpan(DateTime t, DateSpan span) =>
    !t.isBefore(span.start) && t.isBefore(span.end);

Insights _totals(List<Tx> all, DateSpan span) {
  final r = Insights();
  var withdrawn = 0;
  var manual = 0;
  final dayIn = <DateTime, int>{};
  final dayOut = <DateTime, int>{};

  for (final t in all) {
    if (!_inSpan(t.time, span)) continue;
    final day = DateTime(t.time.year, t.time.month, t.time.day);
    final isSpend = t.type == TxType.expense || t.type == TxType.withdrawal;
    final cost = (isSpend ? t.amount : 0) + t.fee;
    if (t.type == TxType.income) {
      r.income += t.amount;
      dayIn.update(day, (v) => v + t.amount, ifAbsent: () => t.amount);
    }
    r.spent += cost;
    if (cost > 0) dayOut.update(day, (v) => v + cost, ifAbsent: () => cost);
    r.fees += t.fee;
    if (t.fee > 0) {
      r.byCategory.update('Fees', (v) => v + t.fee, ifAbsent: () => t.fee);
    }
    if (!isSpend) continue;
    if (t.type == TxType.withdrawal) withdrawn += t.amount;
    if (t.id.startsWith('M-')) manual += t.amount;
    r.byCategory.update(t.category, (v) => v + t.amount, ifAbsent: () => t.amount);
    r.byParty.update(t.party, (v) => v + t.amount, ifAbsent: () => t.amount);
  }

  final overlap = manual < withdrawn ? manual : withdrawn;
  if (overlap > 0) {
    r.spent -= overlap;
    r.byCategory.update('Cash', (v) => v - overlap);
  }

  // Build a continuous day series for the cash-flow chart.
  for (var d = span.start;
      d.isBefore(span.end);
      d = d.add(const Duration(days: 1))) {
    final day = DateTime(d.year, d.month, d.day);
    r.byDay.add(DayFlow(day, dayIn[day] ?? 0, dayOut[day] ?? 0));
  }
  return r;
}

/// Summary for [span], compared with the previous window of the same length.
Insights analyse(
  List<Tx> all,
  DateSpan span,
  Map<String, int> budgets, {
  String periodLabel = 'period',
}) {
  final r = _totals(all, span);
  final prev = _totals(all, span.previous);
  r.previousIncome = prev.income;
  r.previousSpent = prev.spent;

  // Newest known M-PESA balance from any message.
  for (final t in all) {
    if (t.balance != null) {
      r.latestBalance = t.balance;
      break; // all() is newest-first
    }
  }

  if (r.income > 0) {
    final rate = ((r.income - r.spent) * 100 / r.income).round();
    r.advice.add(rate < 0
        ? 'You spent ${ksh(r.spent - r.income)} more than you received this $periodLabel.'
        : 'You kept $rate% of money received this $periodLabel.');
  }
  if (r.previousSpent > 0 && r.spendChangePct.abs() >= 10) {
    r.advice.add(
        'Spending is ${r.spendChangePct.abs()}% ${r.spendChangePct > 0 ? 'higher' : 'lower'} '
        'than the previous $periodLabel.');
  }
  if (r.previousIncome > 0 && r.incomeChangePct.abs() >= 10) {
    r.advice.add(
        'Income is ${r.incomeChangePct.abs()}% ${r.incomeChangePct > 0 ? 'higher' : 'lower'} '
        'than the previous $periodLabel.');
  }
  budgets.forEach((category, limit) {
    final used = r.byCategory[category] ?? 0;
    if (used > limit) {
      r.advice.add('$category is ${ksh(used - limit)} over budget.');
    } else if (used >= limit * 0.8) {
      r.advice.add('$category has used ${(used * 100 / limit).round()}% of its budget.');
    }
  });
  if (r.fees > 0) r.advice.add('Transaction fees: ${ksh(r.fees)}.');
  return r;
}

List<Tx> filterTx(List<Tx> all, DateSpan span, {String query = ''}) {
  final q = query.trim().toLowerCase();
  return [
    for (final t in all)
      if (_inSpan(t.time, span) &&
          (q.isEmpty ||
              t.party.toLowerCase().contains(q) ||
              t.category.toLowerCase().contains(q)))
        t,
  ];
}
