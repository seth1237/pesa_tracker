import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'db.dart';
import 'gate.dart';
import 'insights.dart';
import 'models.dart';
import 'notify.dart';
import 'parser.dart';
import 'party_memory.dart';
import 'pin_page.dart';
import 'range_picker.dart';
import 'splash.dart';
import 'sync.dart';
import 'theme.dart';

const _sms = MethodChannel('pesa/sms');
const _events = MethodChannel('pesa/events');

final GlobalKey<AppGateState> appGateKey = GlobalKey<AppGateState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initNotifications();
  final store = await Store.open();
  runApp(ElevateApp(store));
}

class ElevateApp extends StatefulWidget {
  final Store store;
  const ElevateApp(this.store, {super.key});
  @override
  State<ElevateApp> createState() => _ElevateAppState();
}

class _ElevateAppState extends State<ElevateApp> {
  bool _ready = false;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Elevate',
      locale: const Locale('en'),
      supportedLocales: const [Locale('en')],
      theme: buildPesaTheme(),
      themeMode: ThemeMode.light,
      debugShowCheckedModeBanner: false,
      home: _ready
          ? AppGate(
              key: appGateKey,
              store: widget.store,
              homeBuilder: (store) => Home(store),
            )
          : ElevateSplash(onDone: () => setState(() => _ready = true)),
    );
  }
}

class Home extends StatefulWidget {
  final Store store;
  const Home(this.store, {super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  List<Tx> _txs = [];
  List<String> _customCats = [];
  Map<String, int> _budgets = {};
  BudgetPeriod _budgetPeriod = BudgetPeriod.week;
  DateSpan _span = DateSpan.forPreset(PeriodPreset.week);
  int _tab = 0;
  bool _busy = false;
  String _query = '';
  String? _expandedCategory;

  Store get store => widget.store;
  List<String> get _cats => categoriesWith(_customCats);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _events.setMethodCallHandler((call) async {
      if (call.method == 'action' && call.arguments == 'classify') {
        await _import(forceClassify: true);
      }
    });
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    // Show what is already on the phone first — never wait on SMS.
    await _load();
    await store.applyRememberedToPending();
    await _load();
    try {
      await _sms.invokeMethod<void>('ensurePermissions');
      final action = await _sms.invokeMethod<String>('consumeLaunchAction');
      await _import(
        forceClassify: action == 'classify',
        quiet: true,
      );
    } catch (_) {
      await _import(quiet: true);
    }
    await syncWhenOnline(store);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _events.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Additive SMS update only — existing rows stay put.
      _import(quiet: true);
      syncWhenOnline(store);
    }
  }

  Future<void> _load() async {
    final txs = await store.all();
    final budgets = await store.budgetMap(_budgetPeriod);
    final custom = await store.customCategories();
    if (!mounted) return;
    setState(() {
      _txs = txs;
      _budgets = budgets;
      _customCats = custom;
    });
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _import({
    bool forceClassify = false,
    bool quiet = false,
  }) async {
    if (_busy) return;
    _busy = true;
    try {
      final messages = await _sms.invokeListMethod<Map>('read') ?? [];
      final found = <Tx>[];
      for (final m in messages) {
        final tx = parseMpesa(m['body'] as String,
            received: DateTime.fromMillisecondsSinceEpoch(m['date'] as int));
        if (tx != null) found.add(tx);
      }
      // addNew only inserts unknown ids — never deletes or replaces existing rows.
      final added = await store.addNew(found);
      await store.applyRememberedToPending();
      await _load();
      final autoTagged = added.where((t) => !t.needsReview).length;
      final needsPurpose = added.where((t) => t.needsReview).toList();
      if (added.isNotEmpty && mounted && !quiet) {
        if (autoTagged > 0 && needsPurpose.isEmpty) {
          _say(
            'Imported ${added.length}. Reused saved purposes for known accounts.',
          );
        } else if (autoTagged > 0) {
          _say(
            'Imported ${added.length}. $autoTagged reused saved purposes.',
          );
        } else {
          _say(
            'Imported ${added.length} transaction${added.length == 1 ? '' : 's'}',
          );
        }
      } else if (added.isNotEmpty && mounted && quiet && autoTagged == added.length) {
        // Silent when everything auto-tagged from memory.
      } else if (added.isNotEmpty && mounted && quiet) {
        _say(
          '${added.length} new · ${needsPurpose.length} need a purpose',
        );
      }
      // Only prompt for brand-new unallocated txs (or notification tap).
      final pending = forceClassify
          ? await store.pendingReview()
          : needsPurpose;
      if (pending.isNotEmpty && mounted) {
        final first = pending.first;
        await notifyNeedsPurpose(
          party: first.party,
          amountLabel: ksh(first.amount),
          count: pending.length,
        );
        await _classifyQueue(pending);
        await clearPurposeNotifications();
      }
    } on PlatformException catch (e) {
      if (!quiet) _say(e.message ?? 'Could not read messages');
      await _load();
    } finally {
      _busy = false;
    }
  }

  Future<String?> _createPurpose() async {
    final v = await _ask('New purpose', {
      'Name (e.g. Church, Gym)': '',
    });
    final name = v?[0].trim() ?? '';
    if (name.isEmpty) return null;
    if (name.toLowerCase() == otherCategory.toLowerCase()) {
      _say('Pick a more specific name than Other');
      return null;
    }
    await store.addCustomCategory(name);
    await _load();
    return name;
  }

  Future<void> _renamePurpose(String current) async {
    final v = await _ask('Rename purpose', {'New name': current});
    final name = v?[0].trim() ?? '';
    if (name.isEmpty || name == current) return;
    if (name.toLowerCase() == otherCategory.toLowerCase()) {
      _say('Pick a more specific name than Other');
      return;
    }
    try {
      await store.renameCategory(current, name);
      if (_expandedCategory == current) {
        setState(() => _expandedCategory = name);
      }
      await _load();
      _say('Renamed to “$name”');
    } catch (e) {
      _say(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _removeTxFromPurpose(Tx t, String purpose) async {
    final action = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Remove from $purpose', style: elevateSerif(size: 18)),
        content: Text(
          '${t.party}\n${ksh(t.amount + t.fee)}\n\n'
          'Move this payment to another purpose, or leave it unallocated.',
          style: elevateSans(size: 14, color: PesaColors.ink, height: 1.35),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 'unassign'),
            child: Text('Unallocate',
                style: elevateSans(color: PesaColors.rust, weight: FontWeight.w700)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, 'move'),
            child: const Text('Move…'),
          ),
        ],
      ),
    );
    if (action == null) return;
    if (action == 'unassign') {
      await store.removeFromPurpose(t);
      await _load();
      _say('Removed from $purpose');
      return;
    }
    final next = await _pickCategory(selected: t.category);
    if (next == null) return;
    final cat = await _resolveCategoryChoice(next);
    if (cat == null) return;
    // Only this transaction — do not rewrite the account’s remembered purpose.
    await store.removeFromPurpose(t, newCategory: cat);
    await _load();
    _say('Moved to $cat');
  }

  /// Resolves a picker choice; Other opens the create-purpose flow.
  Future<String?> _resolveCategoryChoice(String? choice) async {
    if (choice == null) return null;
    if (choice == otherCategory) return _createPurpose();
    return choice;
  }

  Future<void> _classifyQueue(List<Tx> items) async {
    // Skip accounts already handled when one classification teaches the rest.
    final doneKeys = <String>{};
    final remaining = [...items];
    while (remaining.isNotEmpty) {
      if (!mounted) return;
      final t = remaining.removeAt(0);
      final key = partyKey(t.party);
      if (doneKeys.contains(key)) continue;
      // May already have been auto-tagged by applyPurposeToParty.
      final stillPending =
          (await store.pendingReview()).any((x) => x.id == t.id);
      if (!stillPending) {
        doneKeys.add(key);
        continue;
      }
      final left = 1 +
          remaining.where((x) => !doneKeys.contains(partyKey(x.party))).length;
      final result = await _classifyDialog(t, remaining: left);
      if (result == null || result.skipAll) return;
      if (result.category != null) {
        final cat = await _resolveCategoryChoice(result.category);
        if (cat != null) {
          await store.setCategory(t, cat);
          doneKeys.add(key);
          await _load();
        }
      }
    }
  }

  Future<({String? category, bool skipAll})?> _classifyDialog(
    Tx t, {
    required int remaining,
  }) {
    return showDialog<({String? category, bool skipAll})>(
      context: context,
      barrierDismissible: true,
      builder: (c) => AlertDialog(
        title: Text(remaining > 1
            ? 'Classify ($remaining left)'
            : 'Classify transaction'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.party, style: const TextStyle(fontWeight: FontWeight.w700, color: PesaColors.ink)),
              const SizedBox(height: 4),
              Text(
                '${ksh(t.amount)} · ${t.time.day}/${t.time.month}/${t.time.year}',
                style: const TextStyle(color: PesaColors.muted),
              ),
              const SizedBox(height: 8),
              Text('Suggested: ${t.category}',
                  style: const TextStyle(color: PesaColors.tealDeep)),
              const SizedBox(height: 6),
              Text(
                'This purpose is remembered for this account next time.',
                style: elevateSans(size: 12, color: PesaColors.muted),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final name in _cats)
                    ChoiceChip(
                      label: Text(name == otherCategory ? 'Other · new' : name),
                      selected: name == t.category,
                      onSelected: (_) =>
                          Navigator.pop(c, (category: name, skipAll: false)),
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, (category: null, skipAll: true)),
            child: const Text('Skip all'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, (category: null, skipAll: false)),
            child: const Text('Skip'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(c, (category: t.category, skipAll: false)),
            child: const Text('Keep suggested'),
          ),
        ],
      ),
    );
  }

  Future<void> _sync() async {
    try {
      await syncNow(store);
      _say('Synced');
    } on OfflineSyncException catch (e) {
      _say(e.message);
    } catch (e) {
      _say('Sync failed: $e');
    }
    await _load();
  }

  Future<List<String>?> _ask(String title, Map<String, String> fields) {
    final inputs = {
      for (final e in fields.entries) e.key: TextEditingController(text: e.value)
    };
    return showDialog<List<String>>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final e in inputs.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  controller: e.value,
                  autofocus: e.key.startsWith('Name'),
                  decoration: InputDecoration(
                    labelText: e.key,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  obscureText: e.key == 'Token',
                  keyboardType: e.key.contains('Ksh') || e.key.contains('Amount')
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : TextInputType.text,
                ),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            onPressed: () =>
                Navigator.pop(c, [for (final i in inputs.values) i.text.trim()]),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<String?> _pickCategory({String? selected}) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (c) => ListView(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Text('Choose purpose',
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                    color: PesaColors.ink)),
          ),
          for (final name in _cats)
            ListTile(
              title: Text(
                name == otherCategory ? 'Other — create new purpose' : name,
                style: TextStyle(
                  color: PesaColors.ink,
                  fontWeight:
                      name == otherCategory ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              trailing: name == selected
                  ? const Icon(Icons.check, color: PesaColors.teal)
                  : (name == otherCategory
                      ? const Icon(Icons.add_circle_outline, color: PesaColors.teal)
                      : null),
              onTap: () => Navigator.pop(c, name),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
    return _resolveCategoryChoice(choice);
  }

  Future<void> _settings() async {
    final email = await store.get('email') ?? '—';
    final url = await store.get('url') ?? '—';
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Account', style: elevateSerif(size: 20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(email, style: elevateSans(weight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(url, style: elevateSans(size: 12, color: PesaColors.muted)),
            const SizedBox(height: 12),
            Text(
              'Your opening PIN stays on this phone and works offline. '
              'Sync runs when you are online.',
              style: elevateSans(size: 12, color: PesaColors.muted, height: 1.35),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.pop(c);
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SetPinPage(
                    store: store,
                    onDone: () {
                      Navigator.of(context).pop();
                      _say('PIN updated');
                    },
                  ),
                ),
              );
            },
            child: const Text('Change PIN'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(c);
              await appGateKey.currentState?.signOut();
            },
            child: Text('Sign out', style: elevateSans(color: PesaColors.rust)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _addCash() async {
    final v = await _ask('Add cash spending', {'Amount (Ksh)': '', 'Paid to': ''});
    if (v == null) return;
    final amount = double.tryParse(v[0]);
    if (amount == null || amount <= 0) return _say('Enter a valid amount');
    final category = await _pickCategory();
    if (category == null) return;
    final now = DateTime.now();
    final added = await store.addNew([
      Tx(
        id: 'M-${now.microsecondsSinceEpoch}',
        type: TxType.expense,
        amount: (amount * 100).round(),
        party: v[1].isEmpty ? 'Cash' : v[1],
        category: category,
        time: now,
        updatedAt: now.millisecondsSinceEpoch,
      )
    ]);
    if (added.isNotEmpty) await store.setCategory(added.first, category);
    await _load();
  }

  Future<void> _setBudget() async {
    final category = await _pickCategory();
    if (category == null) return;
    final label = _budgetPeriod == BudgetPeriod.week ? 'Weekly' : 'Monthly';
    final v = await _ask('$label budget: $category', {
      'Ksh (0 removes it)': '${(_budgets[category] ?? 0) ~/ 100}',
    });
    final amount = double.tryParse(v?[0] ?? '');
    if (amount == null) return;
    await store.setBudget(category, _budgetPeriod, (amount * 100).round());
    await _load();
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showElevateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: DateTimeRange(
        start: _span.start,
        end: _span.end.subtract(const Duration(days: 1)),
      ),
    );
    if (picked == null) return;
    setState(() {
      _span = DateSpan(
        start: DateTime(picked.start.year, picked.start.month, picked.start.day),
        end: DateTime(picked.end.year, picked.end.month, picked.end.day)
            .add(const Duration(days: 1)),
        preset: PeriodPreset.custom,
      );
    });
    await _load();
  }

  void _setPreset(PeriodPreset preset) {
    if (preset == PeriodPreset.custom) {
      _pickCustomRange();
      return;
    }
    setState(() {
      _span = DateSpan.forPreset(preset);
      if (preset == PeriodPreset.week) {
        _budgetPeriod = BudgetPeriod.week;
      } else if (preset == PeriodPreset.month) {
        _budgetPeriod = BudgetPeriod.month;
      }
    });
    _load();
  }

  // --- UI pieces (forest / cream / gold concept) ---------------------------

  BoxDecoration get _softCard => BoxDecoration(
        color: PesaColors.paper,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: PesaColors.forest.withValues(alpha: 0.07),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      );

  Widget _roundAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: PesaColors.forest.withValues(alpha: 0.22)),
              color: PesaColors.paper.withValues(alpha: 0.55),
            ),
            child: Icon(icon, size: 20, color: PesaColors.forest),
          ),
        ),
      ),
    );
  }

  Widget _periodChips() {
    Widget chip(String label, PeriodPreset preset) {
      final selected = _span.preset == preset;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Material(
          color: selected ? PesaColors.forest : PesaColors.creamDeep,
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            onTap: () => _setPreset(preset),
            borderRadius: BorderRadius.circular(22),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Text(
                label,
                style: elevateSans(
                  size: 13,
                  weight: FontWeight.w700,
                  color: selected ? PesaColors.gold : PesaColors.ink,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
      child: Row(children: [
        chip('Today', PeriodPreset.today),
        chip('Week', PeriodPreset.week),
        chip('Month', PeriodPreset.month),
        chip(
          _span.preset == PeriodPreset.custom ? _span.label : 'Custom',
          PeriodPreset.custom,
        ),
      ]),
    );
  }

  Widget _hero(Insights r) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 6, 20, 16),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
      decoration: BoxDecoration(
        color: PesaColors.forest,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: PesaColors.forest.withValues(alpha: 0.35),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Align(
          alignment: Alignment.topRight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _span.label.toUpperCase(),
                style: elevateSans(
                  size: 11,
                  weight: FontWeight.w700,
                  color: PesaColors.gold,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 2),
              const GoldUnderline(width: 56),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          r.latestBalance == null ? '—' : ksh(r.latestBalance!),
          style: elevateSans(
            size: 40,
            weight: FontWeight.w800,
            color: Colors.white,
            letterSpacing: -1,
            height: 1.05,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Available on M-PESA',
          style: elevateSans(
            size: 13,
            color: Colors.white.withValues(alpha: 0.82),
          ),
        ),
        const SizedBox(height: 22),
        Row(children: [
          Expanded(
            child: _heroStat(Icons.south_west_rounded, 'In', ksh(r.income)),
          ),
          Expanded(
            child: _heroStat(Icons.north_east_rounded, 'Out', ksh(r.spent)),
          ),
          Expanded(
            child: _heroStat(Icons.balance_rounded, 'Net', ksh(r.net)),
          ),
        ]),
      ]),
    );
  }

  Widget _heroStat(IconData icon, String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 14, color: PesaColors.goldSoft),
            const SizedBox(width: 4),
            Text(label,
                style: elevateSans(
                    size: 12, weight: FontWeight.w600, color: PesaColors.goldSoft)),
          ]),
          const SizedBox(height: 5),
          Text(value,
              style: elevateSans(
                  size: 15, weight: FontWeight.w800, color: Colors.white)),
        ],
      );

  Widget _sectionTitle(String title, {String? subtitle, Widget? trailing}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: elevateSerif(size: 22)),
              const SizedBox(height: 4),
              const GoldUnderline(width: 44),
              if (subtitle != null) ...[
                const SizedBox(height: 8),
                Text(subtitle,
                    style: elevateSans(size: 12, color: PesaColors.muted)),
              ],
            ],
          ),
        ),
        if (trailing != null) trailing,
      ],
    );
  }

  Widget _sectionCard({
    required String title,
    String? subtitle,
    required Widget child,
    EdgeInsetsGeometry? margin,
    Widget? trailing,
  }) {
    return Container(
      margin: margin ?? const EdgeInsets.fromLTRB(20, 0, 20, 14),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: _softCard,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _sectionTitle(title, subtitle: subtitle, trailing: trailing),
        const SizedBox(height: 16),
        child,
      ]),
    );
  }

  Widget _compareCard(Insights r) {
    Widget row(String label, int current, int previous, int pct) {
      final flat = previous == 0;
      final up = pct > 0;
      final barMax = [current, previous, 1].reduce((a, b) => a > b ? a : b);
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(label,
                  style: elevateSans(weight: FontWeight.w700, color: PesaColors.ink)),
            ),
            Text(ksh(current),
                style: elevateSans(weight: FontWeight.w800, color: PesaColors.ink)),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: flat
                    ? PesaColors.goldSoft
                    : (up ? const Color(0xFFE8D0C6) : PesaColors.goldSoft),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                flat ? 'vs prev' : '${up ? '+' : ''}$pct%',
                style: elevateSans(
                  size: 12,
                  weight: FontWeight.w800,
                  color: flat
                      ? PesaColors.forest
                      : (up ? PesaColors.rust : PesaColors.forest),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: (current / barMax).clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: PesaColors.creamDeep,
              color: PesaColors.forest,
            ),
          ),
        ]),
      );
    }

    return _sectionCard(
      title: 'Comparison',
      subtitle: 'Against the previous ${_span.label.toLowerCase()}',
      child: Column(children: [
        row('Money in', r.income, r.previousIncome, r.incomeChangePct),
        row('Money out', r.spent, r.previousSpent, r.spendChangePct),
      ]),
    );
  }

  IconData _categoryIcon(String name) {
    final n = name.toLowerCase();
    if (n.contains('people')) return Icons.person_outline;
    if (n.contains('food') || n.contains('shop')) return Icons.shopping_bag_outlined;
    if (n.contains('transport')) return Icons.directions_bus_outlined;
    if (n.contains('bill')) return Icons.receipt_long_outlined;
    if (n.contains('airtime') || n.contains('data')) return Icons.phone_iphone_outlined;
    if (n.contains('health')) return Icons.favorite_border;
    if (n.contains('education')) return Icons.school_outlined;
    if (n.contains('entertain')) return Icons.movie_outlined;
    if (n.contains('saving')) return Icons.savings_outlined;
    if (n.contains('cash')) return Icons.payments_outlined;
    if (n.contains('fee')) return Icons.receipt_outlined;
    if (n.contains('income')) return Icons.south_west;
    return Icons.folder_outlined;
  }

  Widget _categoryBar(String name, int used, int? budget, int totalSpent,
      {int index = 0}) {
    final max = budget ?? (totalSpent == 0 ? 1 : totalSpent);
    final value = (used / max).clamp(0.0, 1.0);
    final over = budget != null && used > budget;
    final barColor = over
        ? PesaColors.rust
        : (index % 2 == 0 ? PesaColors.forest : PesaColors.gold);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            margin: const EdgeInsets.only(right: 12, top: 2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: PesaColors.cream,
              border: Border.all(color: PesaColors.creamDeep),
            ),
            child: Icon(_categoryIcon(name), size: 18, color: PesaColors.forest),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(name,
                      style: elevateSans(
                          weight: FontWeight.w700, color: PesaColors.ink)),
                ),
                Text(ksh(used),
                    style: elevateSans(
                        weight: FontWeight.w800,
                        color: over ? PesaColors.rust : PesaColors.ink)),
              ]),
              if (budget != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 6),
                  child: Text('Budget ${ksh(budget)}',
                      style: elevateSans(size: 12, color: PesaColors.muted)),
                )
              else
                const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: value,
                  minHeight: 8,
                  backgroundColor: PesaColors.creamDeep,
                  color: barColor,
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _overview() {
    final periodWord = switch (_span.preset) {
      PeriodPreset.today => 'day',
      PeriodPreset.week => 'week',
      PeriodPreset.month => 'month',
      PeriodPreset.custom => 'period',
    };
    final r = analyse(_txs, _span, _budgets, periodLabel: periodWord);
    List<MapEntry<String, int>> sorted(Map<String, int> m) =>
        m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final cats = sorted(r.byCategory);

    return ColoredBox(
      color: PesaColors.cream,
      child: ListView(padding: const EdgeInsets.only(bottom: 110), children: [
        _periodChips(),
        _hero(r),
        // Sheet-style white block like the concept
        Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 0),
          padding: const EdgeInsets.fromLTRB(8, 18, 8, 8),
          decoration: BoxDecoration(
            color: PesaColors.paper,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: [
              BoxShadow(
                color: PesaColors.forest.withValues(alpha: 0.06),
                blurRadius: 20,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: Column(children: [
            _compareCard(r),
            if (r.advice.isNotEmpty)
              _sectionCard(
                title: 'Notes',
                child: Column(children: [
                  for (final a in r.advice)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('•  ',
                              style: TextStyle(
                                  color: PesaColors.gold,
                                  fontWeight: FontWeight.w900)),
                          Expanded(
                            child: Text(a,
                                style: elevateSans(
                                    size: 14, color: PesaColors.ink, height: 1.4)),
                          ),
                        ],
                      ),
                    ),
                ]),
              ),
            if (cats.isNotEmpty)
              _sectionCard(
                title: 'Where it goes',
                subtitle: 'Tap Categories for the full breakdown',
                child: Column(children: [
                  for (var i = 0; i < cats.take(6).length; i++)
                    _categoryBar(
                      cats[i].key,
                      cats[i].value,
                      _budgets[cats[i].key],
                      r.spent,
                      index: i,
                    ),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _history() {
    final items = filterTx(_txs, _span, query: _query);
    return ColoredBox(
      color: PesaColors.paperAlt,
      child: Column(children: [
        _periodChips(),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            style: const TextStyle(color: PesaColors.ink),
            decoration: InputDecoration(
              hintText: 'Search payee or purpose',
              prefixIcon: const Icon(Icons.search, color: PesaColors.forest),
              filled: true,
              fillColor: PesaColors.paper,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? const Center(
                  child: Text('No transactions in this period',
                      style: TextStyle(color: PesaColors.ink)))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 110),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final t = items[i];
                    final sign = switch (t.type) {
                      TxType.income => '+',
                      TxType.transfer => '',
                      _ => '-',
                    };
                    final color = switch (t.type) {
                      TxType.income => PesaColors.tealDeep,
                      TxType.transfer => PesaColors.muted,
                      _ => PesaColors.ink,
                    };
                    return Material(
                      color: Colors.white,
                      elevation: 0,
                      shadowColor: Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () async {
                          final category =
                              await _pickCategory(selected: t.category);
                          if (category == null) return;
                          await store.setCategory(t, category);
                          await _load();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: _softCard.copyWith(
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: PesaColors.ink.withValues(alpha: 0.04),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Row(children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(t.party,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: PesaColors.ink,
                                          fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${t.category} · ${t.time.day}/${t.time.month}/${t.time.year}'
                                    '${t.needsReview ? ' · needs purpose' : ''}',
                                    style: const TextStyle(
                                        color: PesaColors.muted, fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            Text('$sign${ksh(t.amount)}',
                                style: TextStyle(
                                    color: color, fontWeight: FontWeight.w800)),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }

  Widget _categoriesTab() {
    final periodWord = switch (_span.preset) {
      PeriodPreset.today => 'day',
      PeriodPreset.week => 'week',
      PeriodPreset.month => 'month',
      PeriodPreset.custom => 'period',
    };
    final r = analyse(_txs, _span, _budgets, periodLabel: periodWord);
    final sorted = r.byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final items = filterTx(_txs, _span);

    return ColoredBox(
      color: PesaColors.paperAlt,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 110),
        children: [
          _periodChips(),
          _sectionCard(
            title: 'Spend by purpose',
            subtitle: sorted.isEmpty
                ? 'Nothing spent in this period yet'
                : '${sorted.length} purposes · ${ksh(r.spent)} out',
            trailing: TextButton.icon(
              onPressed: () async {
                final name = await _createPurpose();
                if (name != null) _say('Added “$name”');
              },
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New'),
            ),
            child: sorted.isEmpty
                ? const Text(
                    'Import M-PESA messages or add cash out to see a breakdown.',
                    style: TextStyle(color: PesaColors.muted))
                : Column(children: [
                    for (final e in sorted) ...[
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => setState(() {
                          _expandedCategory =
                              _expandedCategory == e.key ? null : e.key;
                        }),
                        onLongPress: () => _renamePurpose(e.key),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: _categoryBar(
                                    e.key, e.value, _budgets[e.key], r.spent),
                              ),
                              IconButton(
                                tooltip: 'Rename purpose',
                                onPressed: () => _renamePurpose(e.key),
                                icon: const Icon(Icons.edit_outlined,
                                    size: 18, color: PesaColors.muted),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_expandedCategory == e.key)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                          decoration: BoxDecoration(
                            color: PesaColors.paperAlt,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Tap a payment to remove or move it',
                                style: elevateSans(
                                    size: 12, color: PesaColors.muted),
                              ),
                              const SizedBox(height: 6),
                              for (final t in items.where((x) =>
                                  x.category == e.key &&
                                  (x.type == TxType.expense ||
                                      x.type == TxType.withdrawal ||
                                      x.fee > 0)))
                                InkWell(
                                  onTap: () => _removeTxFromPurpose(t, e.key),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 8),
                                    child: Row(children: [
                                      Expanded(
                                        child: Text(t.party,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                color: PesaColors.ink,
                                                fontWeight: FontWeight.w600)),
                                      ),
                                      Text(ksh(t.amount + t.fee),
                                          style: const TextStyle(
                                              color: PesaColors.ink,
                                              fontWeight: FontWeight.w800)),
                                      const SizedBox(width: 6),
                                      const Icon(Icons.close,
                                          size: 16, color: PesaColors.muted),
                                    ]),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ]),
          ),
          if (_customCats.isNotEmpty)
            _sectionCard(
              title: 'Your purposes',
              subtitle: 'Tap a name to rename it',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final name in _customCats)
                    ActionChip(
                      avatar: const Icon(Icons.edit_outlined,
                          size: 16, color: PesaColors.forest),
                      label: Text(name,
                          style: const TextStyle(
                              color: PesaColors.ink,
                              fontWeight: FontWeight.w600)),
                      backgroundColor: PesaColors.tealMist,
                      onPressed: () => _renamePurpose(name),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _budgetsTab() {
    final span = _budgetPeriod == BudgetPeriod.week
        ? DateSpan.forPreset(PeriodPreset.week)
        : DateSpan.forPreset(PeriodPreset.month);
    final r = analyse(_txs, span, _budgets,
        periodLabel: _budgetPeriod == BudgetPeriod.week ? 'week' : 'month');

    return ColoredBox(
      color: PesaColors.paperAlt,
      child: ListView(padding: const EdgeInsets.fromLTRB(20, 14, 20, 110), children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: _softCard.copyWith(borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            Expanded(child: _budgetToggle('Weekly', BudgetPeriod.week)),
            Expanded(child: _budgetToggle('Monthly', BudgetPeriod.month)),
          ]),
        ),
        const SizedBox(height: 14),
        _sectionCard(
          margin: EdgeInsets.zero,
          title: '${_budgetPeriod == BudgetPeriod.week ? 'Weekly' : 'Monthly'} budgets',
          subtitle: 'Limits for ${_budgetPeriod == BudgetPeriod.week ? 'this week' : 'this month'}',
          child: Column(children: [
            if (_budgets.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('No budgets yet. Add one for a purpose you care about.',
                    style: TextStyle(color: PesaColors.ink)),
              ),
            for (final e in _budgets.entries)
              _categoryBar(e.key, r.byCategory[e.key] ?? 0, e.value, r.spent),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _setBudget,
                icon: const Icon(Icons.add),
                label: const Text('Set a budget'),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _budgetToggle(String label, BudgetPeriod period) {
    final selected = _budgetPeriod == period;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        setState(() => _budgetPeriod = period);
        await _load();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: selected ? PesaColors.ink : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: elevateSans(
            weight: FontWeight.w800,
            color: selected ? PesaColors.gold : PesaColors.ink,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PesaColors.cream,
      appBar: AppBar(
        backgroundColor: PesaColors.cream,
        foregroundColor: PesaColors.forest,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: Text('elevate', style: elevateSerif(size: 26, weight: FontWeight.w700)),
        actions: [
          _roundAction(
            icon: Icons.sms_outlined,
            tooltip: 'Read SMS',
            onPressed: _import,
          ),
          _roundAction(
            icon: Icons.sync_rounded,
            tooltip: 'Sync',
            onPressed: _sync,
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: _roundAction(
              icon: Icons.settings_outlined,
              tooltip: 'Settings',
              onPressed: _settings,
            ),
          ),
        ],
      ),
      body: switch (_tab) {
        0 => _overview(),
        1 => _history(),
        2 => _categoriesTab(),
        _ => _budgetsTab(),
      },
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addCash,
        backgroundColor: PesaColors.gold,
        foregroundColor: PesaColors.forestDeep,
        icon: const Icon(Icons.add),
        label: Text('Cash out',
            style: elevateSans(weight: FontWeight.w700, color: PesaColors.forestDeep)),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart_rounded),
            label: 'Activity',
          ),
          NavigationDestination(
            icon: Icon(Icons.grid_view_outlined),
            selectedIcon: Icon(Icons.grid_view_rounded),
            label: 'Categories',
          ),
          NavigationDestination(
            icon: Icon(Icons.pie_chart_outline),
            selectedIcon: Icon(Icons.pie_chart),
            label: 'Budgets',
          ),
        ],
      ),
    );
  }
}
