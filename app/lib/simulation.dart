import 'auth.dart';
import 'db.dart';
import 'models.dart';

/// Enable with: flutter run --dart-define=SIMULATION=true
const simulationMode =
    bool.fromEnvironment('SIMULATION', defaultValue: false);

/// Seeds a local demo account, PIN (1234), sample M-PESA activity, and budgets
/// so the redesigned UI can be walked without SMS or a real login.
Future<void> prepareSimulation(Store store) async {
  if (!simulationMode) return;
  if (await store.get('simulation_seeded') == '1') {
    await markActive(store);
    return;
  }

  await saveSession(
    store,
    AuthSession(
      url: defaultServerUrl,
      token: 'sim-demo-token',
      email: 'demo@elevate.sim',
      expiresAt: DateTime.now().add(const Duration(days: 3650)),
    ),
  );
  await setPin(store, '1234');
  await markActive(store);

  final now = DateTime.now();
  int cents(int ksh) => ksh * 100;
  DateTime daysAgo(int d, {int hour = 12, int minute = 0}) =>
      DateTime(now.year, now.month, now.day - d, hour, minute);

  final txs = <Tx>[
    Tx(
      id: 'SIMBAL01',
      type: TxType.income,
      amount: cents(25000),
      fee: 0,
      balance: cents(18420),
      party: 'Salary · ACME LTD',
      category: 'Income',
      time: daysAgo(6, hour: 9, minute: 5),
      updatedAt: daysAgo(6, hour: 9, minute: 5).millisecondsSinceEpoch,
    ),
    Tx(
      id: 'SIMOUT01',
      type: TxType.expense,
      amount: cents(450),
      fee: cents(6),
      balance: cents(17964),
      party: 'Naivas Westlands',
      category: 'Food & Shopping',
      time: daysAgo(5, hour: 18, minute: 22),
      updatedAt: daysAgo(5, hour: 18, minute: 22).millisecondsSinceEpoch,
    ),
    Tx(
      id: 'SIMOUT02',
      type: TxType.expense,
      amount: cents(120),
      fee: cents(3),
      balance: cents(17841),
      party: 'Java House Junction',
      category: 'Food & Shopping',
      time: daysAgo(4, hour: 13, minute: 10),
      updatedAt: daysAgo(4, hour: 13, minute: 10).millisecondsSinceEpoch,
    ),
    Tx(
      id: 'SIMOUT03',
      type: TxType.expense,
      amount: cents(80),
      fee: cents(2),
      balance: cents(17759),
      party: 'Bolt · Trip',
      category: 'Transport',
      time: daysAgo(4, hour: 8, minute: 40),
      updatedAt: daysAgo(4, hour: 8, minute: 40).millisecondsSinceEpoch,
    ),
    Tx(
      id: 'SIMOUT04',
      type: TxType.expense,
      amount: cents(1500),
      fee: cents(22),
      balance: cents(16237),
      party: 'Safaricom · Data',
      category: 'Airtime & Data',
      time: daysAgo(3, hour: 11, minute: 2),
      updatedAt: daysAgo(3, hour: 11, minute: 2).millisecondsSinceEpoch,
    ),
    Tx(
      id: 'SIMOUT05',
      type: TxType.expense,
      amount: cents(2200),
      fee: cents(33),
      balance: cents(14004),
      party: 'KPLC Prepaid',
      category: 'Bills',
      time: daysAgo(2, hour: 16, minute: 45),
      updatedAt: daysAgo(2, hour: 16, minute: 45).millisecondsSinceEpoch,
    ),
    Tx(
      id: 'SIMIN01',
      type: TxType.income,
      amount: cents(3000),
      fee: 0,
      balance: cents(17004),
      party: 'Jane Wanjiku',
      category: 'People',
      time: daysAgo(2, hour: 19, minute: 12),
      updatedAt: daysAgo(2, hour: 19, minute: 12).millisecondsSinceEpoch,
    ),
    Tx(
      id: 'SIMOUT06',
      type: TxType.expense,
      amount: cents(650),
      fee: cents(11),
      balance: cents(16343),
      party: 'Carrefour Two Rivers',
      category: 'Food & Shopping',
      time: daysAgo(1, hour: 17, minute: 30),
      updatedAt: daysAgo(1, hour: 17, minute: 30).millisecondsSinceEpoch,
    ),
    Tx(
      id: 'SIMOUT07',
      type: TxType.withdrawal,
      amount: cents(2000),
      fee: cents(27),
      balance: cents(14316),
      party: 'Agent · Westlands',
      category: 'Cash',
      time: daysAgo(1, hour: 10, minute: 5),
      updatedAt: daysAgo(1, hour: 10, minute: 5).millisecondsSinceEpoch,
    ),
    Tx(
      id: 'SIMOUT08',
      type: TxType.expense,
      amount: cents(350),
      fee: cents(7),
      balance: cents(13959),
      party: 'Artcaffe Village Market',
      category: 'Food & Shopping',
      time: daysAgo(0, hour: 12, minute: 48),
      updatedAt: daysAgo(0, hour: 12, minute: 48).millisecondsSinceEpoch,
      needsReview: false,
    ),
    Tx(
      id: 'SIMREV01',
      type: TxType.expense,
      amount: cents(500),
      fee: cents(11),
      balance: cents(13448),
      party: 'Unknown Till 882211',
      category: 'Other',
      time: daysAgo(0, hour: 9, minute: 15),
      updatedAt: daysAgo(0, hour: 9, minute: 15).millisecondsSinceEpoch,
      needsReview: true,
    ),
  ];

  await store.addNew(txs);
  await store.setBudget('Food & Shopping', BudgetPeriod.week, cents(4000));
  await store.setBudget('Transport', BudgetPeriod.week, cents(1500));
  await store.setBudget('Airtime & Data', BudgetPeriod.week, cents(2000));
  await store.setBudget('Bills', BudgetPeriod.month, cents(8000));
  await store.setBudget('Food & Shopping', BudgetPeriod.month, cents(15000));
  await store.set('simulation_seeded', '1');
  await markActive(store);
}
