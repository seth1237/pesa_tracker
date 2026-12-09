import 'package:flutter_test/flutter_test.dart';
import 'package:pesa_tracker/insights.dart';
import 'package:pesa_tracker/models.dart';
import 'package:pesa_tracker/parser.dart';

// Made-up messages that follow the M-PESA wording.
const tail = 'on 3/12/26 at 2:15 PM. New M-PESA balance is Ksh4,500.00. Transaction cost, Ksh13.00.';

void main() {
  void check(String sms, TxType type, int amount, String party, String category) {
    final t = parseMpesa(sms);
    expect(t, isNotNull, reason: sms);
    expect([t!.type, t.amount, t.party, t.category], [type, amount, party, category], reason: sms);
  }

  test('message types', () {
    check('TLC1AAAAA1 Confirmed. Ksh1,000.00 sent to JANE DOE 0712345678 $tail',
        TxType.expense, 100000, 'JANE DOE 0712345678', 'People');
    check('TLC1AAAAA2 Confirmed. Ksh850.50 paid to NAIVAS WESTLANDS. $tail',
        TxType.expense, 85050, 'NAIVAS WESTLANDS', 'Food & Shopping');
    check('TLC1AAAAA3 Confirmed. Ksh500.00 sent to KPLC PREPAID for account 123456 $tail',
        TxType.expense, 50000, 'KPLC PREPAID for account 123456', 'Bills');
    check('TLC1AAAAA4 Confirmed.You have received Ksh2,000.00 from JOHN DOE 0700000000 on 3/12/26 at 9:00 AM New M-PESA balance is Ksh6,000.00.',
        TxType.income, 200000, 'JOHN DOE 0700000000', 'Income');
    check('TLC1AAAAA5 Confirmed.on 3/12/26 at 12:05 PMWithdraw Ksh1,500.00 from 12345 - TOWN AGENT New M-PESA balance is Ksh900.00. Transaction cost, Ksh29.00.',
        TxType.withdrawal, 150000, '12345 - TOWN AGENT', 'Cash');
    check('TLC1AAAAA6 Confirmed. On 3/12/26 at 8:00 AM Give Ksh3,000.00 cash to TOWN AGENT New M-PESA balance is Ksh3,900.00.',
        TxType.transfer, 300000, 'TOWN AGENT', 'Cash');
    check('TLC1AAAAA7 confirmed.You bought Ksh50.00 of airtime on 3/12/26 at 7:00 PM.New M-PESA balance is Ksh850.00.',
        TxType.expense, 5000, 'Airtime', 'Airtime & Data');
    check('TLC1AAAAA8 Confirmed.Ksh700.00 transferred to M-Shwari account on 3/12/26 at 6:00 PM. M-PESA balance is Ksh150.00.',
        TxType.transfer, 70000, 'M-Shwari', 'Savings');
  });

  test('date, fee and balance', () {
    final t = parseMpesa('TLC1AAAAA1 Confirmed. Ksh100.00 paid to SHOP. $tail')!;
    expect(t.time, DateTime(2026, 12, 3, 14, 15));
    expect(t.fee, 1300);
    expect(t.balance, 450000);
  });

  test('ignores non-transactions', () {
    expect(parseMpesa('Failed. You do not have enough money in your M-PESA account.'), isNull);
    expect(parseMpesa('TLC1AAAAA9 Confirmed. Your account balance was: M-PESA Account : Ksh10.00'), isNull);
    expect(parseMpesa('Win Ksh1,000 today!'), isNull);
  });

  test('logged cash is not counted twice', () {
    Tx tx(String id, TxType type, int amount, String category) => Tx(
        id: id, type: type, amount: amount, party: 'x', category: category,
        time: DateTime(2026, 12, 3), updatedAt: 0);
    final span = DateSpan(
      start: DateTime(2026, 12, 1),
      end: DateTime(2026, 12, 8),
      preset: PeriodPreset.custom,
    );
    final r = analyse([
      tx('A', TxType.withdrawal, 100000, 'Cash'),
      tx('M-1', TxType.expense, 30000, 'Transport'),
    ], span, {});
    expect(r.spent, 100000);
    expect(r.byCategory, {'Cash': 70000, 'Transport': 30000});
  });

  test('period comparison uses previous window', () {
    Tx tx(DateTime time, int amount) => Tx(
        id: 'T${time.millisecondsSinceEpoch}',
        type: TxType.expense,
        amount: amount,
        party: 'x',
        category: 'Other',
        time: time,
        updatedAt: 0);
    final span = DateSpan(
      start: DateTime(2026, 12, 1),
      end: DateTime(2026, 12, 8),
      preset: PeriodPreset.week,
    );
    final r = analyse([
      tx(DateTime(2026, 12, 3), 50000),
      tx(DateTime(2026, 11, 26), 100000),
    ], span, {});
    expect(r.spent, 50000);
    expect(r.previousSpent, 100000);
    expect(r.spendChangePct, -50);
  });
}
