import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'db.dart';
import 'gate.dart';
import 'goals.dart';
import 'insights.dart';
import 'models.dart';
import 'notify.dart';
import 'parser.dart';
import 'party_memory.dart';
import 'pin_page.dart';
import 'plan_tab.dart';
import 'range_picker.dart';
import 'simulation.dart';
import 'splash.dart';
import 'sync.dart';
import 'theme.dart';
import 'biometrics.dart';
import 'partners.dart';
import 'together_tab.dart';
import 'updater.dart';
import 'wins.dart';

const _sms = MethodChannel('pesa/sms');
const _events = MethodChannel('pesa/events');

final GlobalKey<AppGateState> appGateKey = GlobalKey<AppGateState>();
final GlobalKey<_ElevateAppState> elevateAppKey = GlobalKey<_ElevateAppState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initNotifications();
  final store = await Store.open();
  await prepareSimulation(store);
  // Native default is dark until a saved preference says otherwise.
  final saved = await store.get('theme_mode');
  final dark = saved != 'light';
  PesaColors.useDark(dark);
  applySystemOverlay(dark);
  runApp(ElevateApp(store, key: elevateAppKey, startDark: dark));
}

class ElevateApp extends StatefulWidget {
  final Store store;
  final bool startDark;
  const ElevateApp(this.store, {super.key, this.startDark = true});
  @override
  State<ElevateApp> createState() => _ElevateAppState();
}

class _ElevateAppState extends State<ElevateApp> {
  bool _ready = false;
  late bool _dark;

  @override
  void initState() {
    super.initState();
    _dark = widget.startDark;
  }

  bool get isDark => _dark;

  Future<void> setDark(bool dark) async {
    if (_dark == dark) return;
    PesaColors.useDark(dark);
    applySystemOverlay(dark);
    await widget.store.set('theme_mode', dark ? 'dark' : 'light');
    if (!mounted) return;
    setState(() => _dark = dark);
  }

  Future<void> toggleTheme() => setDark(!_dark);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Elevate',
      locale: const Locale('en'),
      supportedLocales: const [Locale('en')],
      theme: buildPesaTheme(dark: false),
      darkTheme: buildPesaTheme(dark: true),
      themeMode: _dark ? ThemeMode.dark : ThemeMode.light,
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
  PlanSegment _planSegment = PlanSegment.budgets;
  bool _busy = false;
  String _query = '';
  String? _expandedCategory;
  /// Activity filter: all | needs | in | out
  String _activityFilter = 'all';
  List<Goal> _goals = [];
  Map<String, int> _goalContributed = {};
  WinEvent? _todaysWin;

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
    if (!simulationMode) {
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
      // Quiet background check — only prompts when a newer build exists.
      unawaited(_checkForAppUpdate(quiet: true));
    }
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
    await syncGoalProgress(store, txs);
    final weekBudgets = await store.budgetMap(BudgetPeriod.week);
    await evaluateUnderBudgetWeek(store, txs, weekBudgets);
    final win = await evaluateTodaysWin(store, txs);
    await refreshStreak(store);
    final goals = await store.goals(includeClosed: false);
    final contributed = await store.contributedCentsMap();
    await store.achievements();
    WinEvent? showWin = win;
    if (showWin != null && showWin.dismissed) showWin = null;
    if (showWin == null) {
      final today = await store.winEvents(
          type: 'todays_win', dayKey: dayKeyOf(DateTime.now()));
      if (today.isNotEmpty && !today.first.dismissed) showWin = today.first;
    }
    if (!mounted) return;
    setState(() {
      _txs = txs;
      _budgets = budgets;
      _customCats = custom;
      _goals = goals;
      _goalContributed = contributed;
      _todaysWin = showWin;
    });
    unawaited(syncPartnerSnapshots(store, txs, goals, contributed));
    unawaited(_syncPartnerInbox());
  }

  Future<void> _syncPartnerInbox() async {
    final n = await syncPartnerInbox(store);
    if (n <= 0) return;
    final unseen = await store.unseenPartnerReactions();
    if (unseen.isEmpty) return;
    final cheers = unseen.where((r) => r['kind'] == 'cheer').length;
    final nudges = unseen.where((r) => r['kind'] == 'nudge').length;
    await notifyPartnerSocial(cheers: cheers, nudges: nudges);
    await store.markPartnerReactionsSeen();
  }

  void _openPlan(PlanSegment segment) {
    setState(() {
      _tab = 2;
      _planSegment = segment;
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
        backgroundColor: PesaColors.surface,
        title: Text('Remove from $purpose', style: elevateTitle(size: 18)),
        content: Text(
          '${t.party}\n${ksh(t.amount + t.fee)}\n\n'
          'Move this payment to another purpose, or leave it unallocated.',
          style: elevateBody(color: PesaColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text('Cancel', style: elevateBody(color: PesaColors.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 'unassign'),
            child: Text('Unallocate',
                style: elevateBody(color: PesaColors.coral, weight: FontWeight.w700)),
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
        backgroundColor: PesaColors.surface,
        title: Text(
          remaining > 1
              ? 'Classify ($remaining left)'
              : 'Classify transaction',
          style: elevateTitle(size: 18),
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.party, style: elevateTitle(size: 16)),
              const SizedBox(height: 4),
              Text(
                '${ksh(t.amount)} · ${t.time.day}/${t.time.month}/${t.time.year}',
                style: elevateBody(size: 13, color: PesaColors.textMuted),
              ),
              const SizedBox(height: 8),
              Text('Suggested: ${t.category}',
                  style: elevateBody(size: 13, color: PesaColors.emerald)),
              const SizedBox(height: 6),
              Text(
                'This purpose is remembered for this account next time.',
                style: elevateBody(size: 12, color: PesaColors.textMuted),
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
                      selectedColor: PesaColors.lime.withValues(alpha: 0.35),
                      backgroundColor: PesaColors.surface2,
                      labelStyle: elevateBody(
                        size: 13,
                        color: name == t.category
                            ? PesaColors.lime
                            : PesaColors.text,
                      ),
                      side: BorderSide(color: PesaColors.line),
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
            child: Text('Skip all',
                style: elevateBody(color: PesaColors.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, (category: null, skipAll: false)),
            child: Text('Skip', style: elevateBody(color: PesaColors.textMuted)),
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
        backgroundColor: PesaColors.surface,
        title: Text(title, style: elevateTitle(size: 18)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final e in inputs.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  controller: e.value,
                  autofocus: e.key.startsWith('Name'),
                  style: elevateBody(),
                  decoration: InputDecoration(
                    labelText: e.key,
                    labelStyle: elevateBody(color: PesaColors.textMuted),
                    filled: true,
                    fillColor: PesaColors.surface2,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: PesaColors.line),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: PesaColors.line),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: PesaColors.brand),
                    ),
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
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text('Cancel',
                style: elevateBody(color: PesaColors.textMuted)),
          ),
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
      sheetAnimationStyle: elevateSheetStyle(context),
      showDragHandle: true,
      backgroundColor: PesaColors.surface,
      builder: (c) => ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Text('Choose purpose', style: elevateTitle(size: 18)),
          ),
          for (final name in _cats)
            ListTile(
              title: Text(
                name == otherCategory ? 'Other — create new purpose' : name,
                style: elevateBody(
                  weight: name == otherCategory
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
              ),
              trailing: name == selected
                  ? Icon(Icons.check, color: PesaColors.brand)
                  : (name == otherCategory
                      ? Icon(Icons.add_circle_outline,
                          color: PesaColors.brand)
                      : null),
              onTap: () => Navigator.pop(c, name),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
    return _resolveCategoryChoice(choice);
  }

  Future<void> _checkForAppUpdate({bool quiet = false}) async {
    try {
      final check = await checkForUpdate(store);
      if (!mounted) return;
      if (!check.updateAvailable || check.latest == null) {
        if (!quiet) {
          _say('You’re on ${check.current.version} (${check.current.buildNumber}) — up to date.');
        }
        return;
      }
      final latest = check.latest!;
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: PesaColors.surface,
          title: Text('Update available', style: elevateTitle(size: 18)),
          content: Text(
            'Elevate ${latest.version} is ready'
            '${latest.notes == null || latest.notes!.isEmpty ? '.' : ':\n\n${latest.notes}'}'
            '\n\nCurrent: ${check.current.version} (${check.current.buildNumber})',
            style: elevateBody(color: PesaColors.textMuted),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text('Later',
                  style: elevateBody(color: PesaColors.textMuted)),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Download'),
            ),
          ],
        ),
      );
      if (go != true || !mounted) return;
      await _downloadAndInstall(latest);
    } catch (e) {
      if (!quiet) _say('Update check failed: $e');
    }
  }

  Future<void> _downloadAndInstall(AppRelease release) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(minutes: 5),
        content: Text('Downloading Elevate ${release.version}…'),
      ),
    );
    try {
      final file = await downloadRelease(release);
      messenger.hideCurrentSnackBar();
      if (!mounted) return;
      final install = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: PesaColors.surface,
          title: Text('Install update', style: elevateTitle(size: 18)),
          content: Text(
            'Elevate ${release.version} downloaded. Android will ask you to confirm installing over the current app.',
            style: elevateBody(color: PesaColors.textMuted),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text('Cancel',
                  style: elevateBody(color: PesaColors.textMuted)),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Install'),
            ),
          ],
        ),
      );
      if (install == true) await installApkFile(file);
    } catch (e) {
      messenger.hideCurrentSnackBar();
      _say(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _settings() async {
    final email = await store.get('email') ?? '—';
    final url = await store.get('url') ?? '—';
    final info = await currentPackageInfo();
    final bioSupported = await deviceSupportsBiometrics();
    var bioOn = await biometricUnlockEnabled(store);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) {
        final dark = elevateAppKey.currentState?.isDark ?? PesaColors.isDark;
        return StatefulBuilder(builder: (c, setLocal) {
          return AlertDialog(
          backgroundColor: PesaColors.surface,
          title: Text('Account', style: elevateTitle(size: 20)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(email, style: elevateBody(weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(url,
                  style: elevateBody(size: 12, color: PesaColors.textMuted)),
              const SizedBox(height: 8),
              Text(
                'App ${info.version} (${info.buildNumber})',
                style: elevateBody(size: 12, color: PesaColors.textMuted),
              ),
              const SizedBox(height: 12),
              Text(
                'Your opening PIN stays on this phone and works offline. '
                'Sync runs when you are online.',
                style: elevateBody(size: 12, color: PesaColors.textMuted),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () async {
                  Navigator.pop(c);
                  await openSharingCentre(context, store);
                },
                child: Text('Sharing centre',
                    style: elevateBody(
                        weight: FontWeight.w700, color: PesaColors.brand)),
              ),
              if (bioSupported) ...[
                const SizedBox(height: 4),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Unlock with fingerprint',
                      style: elevateBody(weight: FontWeight.w700)),
                  subtitle: Text(
                    'PIN stays as backup',
                    style: elevateBody(size: 12, color: PesaColors.textMuted),
                  ),
                  value: bioOn,
                  activeThumbColor: PesaColors.onCta,
                  activeTrackColor: PesaColors.cta,
                  onChanged: (v) async {
                    await setBiometricUnlockEnabled(store, v);
                    setLocal(() => bioOn = v);
                  },
                ),
              ],
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Dark mode',
                    style: elevateBody(weight: FontWeight.w700)),
                subtitle: Text(
                  dark ? 'On — native look' : 'Off — light glass',
                  style: elevateBody(size: 12, color: PesaColors.textMuted),
                ),
                value: dark,
                activeThumbColor: PesaColors.onCta,
                activeTrackColor: PesaColors.cta,
                onChanged: (v) async {
                  await elevateAppKey.currentState?.setDark(v);
                  if (c.mounted) Navigator.pop(c);
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(c);
                await _checkForAppUpdate(quiet: false);
              },
              child: Text('Check for updates',
                  style: elevateBody(color: PesaColors.brand)),
            ),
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
              child: Text('Change PIN',
                  style: elevateBody(color: PesaColors.brand)),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(c);
                await appGateKey.currentState?.signOut();
              },
              child: Text('Sign out',
                  style: elevateBody(color: PesaColors.coral)),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Close'),
            ),
          ],
        );
        });
      },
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


  // --- UI pieces (light glass) ----------------------------------------------

  BoxDecoration get _softCard => BoxDecoration(
        color: PesaColors.surface,
        borderRadius: ElevateRadii.xlAll,
        border: Border.all(
          color: PesaColors.isDark
              ? Colors.white.withValues(alpha: 0.06)
              : PesaColors.line,
        ),
        boxShadow: ElevateShadows.surface(PesaColors.isDark, PesaColors.forest),
      );

  Widget _glassCard({
    required Widget child,
    EdgeInsetsGeometry? padding,
    EdgeInsetsGeometry? margin,
  }) {
    return ElevateSurface(
      margin: margin ?? const EdgeInsets.fromLTRB(ElevateSpace.md, 0, ElevateSpace.md, ElevateSpace.sm),
      padding: padding ?? const EdgeInsets.fromLTRB(ElevateSpace.md, ElevateSpace.md, ElevateSpace.md, 14),
      child: child,
    );
  }

  Widget _roundAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Padding(
      padding: const EdgeInsets.only(left: ElevateSpace.xxs),
      child: Tooltip(
        message: tooltip,
        child: Semantics(
          button: true,
          label: tooltip,
          child: ElevatePressable(
            onPressed: onPressed,
            semanticLabel: tooltip,
            child: GlassPanel(
              borderRadius: BorderRadius.circular(20),
              padding: EdgeInsets.zero,
              margin: EdgeInsets.zero,
              opacity: 0.55,
              blur: 12,
              shadows: const [],
              child: SizedBox(
                width: ElevateTouch.min,
                height: ElevateTouch.min,
                child: Icon(icon, size: 18, color: PesaColors.brand),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _periodChips() {
    Widget seg(String label, PeriodPreset preset, {IconData? icon}) {
      final selected = _span.preset == preset;
      return Expanded(
        child: Material(
          color: selected ? PesaColors.chipSelected : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: () => _setPreset(preset),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon,
                        size: 14,
                        color: selected
                            ? PesaColors.onChipSelected
                            : PesaColors.textMuted),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    label,
                    style: elevateBody(
                      size: 12,
                      weight: FontWeight.w700,
                      color: selected
                          ? PesaColors.onChipSelected
                          : PesaColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return ElevateSurface(
      margin: const EdgeInsets.fromLTRB(ElevateSpace.md, ElevateSpace.xs, ElevateSpace.md, 10),
      padding: const EdgeInsets.all(ElevateSpace.xxs),
      borderRadius: ElevateRadii.lgAll,
      child: Row(children: [
        seg('Today', PeriodPreset.today),
        seg('Week', PeriodPreset.week),
        seg('Month', PeriodPreset.month),
        seg(
          'Custom',
          PeriodPreset.custom,
          icon: Icons.calendar_today_outlined,
        ),
      ]),
    );
  }

  Widget _delta(int pct, {bool invert = false}) {
    if (pct == 0) {
      return Text('—', style: elevateBody(size: 11, color: PesaColors.textMuted));
    }
    final up = pct > 0;
    final good = invert ? !up : up;
    final color = good ? PesaColors.emerald : PesaColors.coral;
    return Text(
      '${up ? '▲' : '▼'} ${pct.abs()}%',
      style: elevateBody(size: 11, weight: FontWeight.w700, color: color),
    );
  }

  Widget _bentoTile({
    required String label,
    required String value,
    required Color accent,
    required IconData icon,
    required Widget delta,
  }) {
    return Expanded(
      child: ElevateSurface(
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.all(ElevateSpace.sm),
        borderRadius: ElevateRadii.lgAll,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(icon, size: 13, color: accent),
              ),
              const SizedBox(width: 6),
              Text(label, style: elevateLabel(color: PesaColors.textMuted)),
            ]),
            const SizedBox(height: 10),
            Text(value, style: elevateTitle(size: 15)),
            const SizedBox(height: 4),
            delta,
          ],
        ),
      ),
    );
  }

  Widget _cashFlowChart(Insights r) {
    final days = r.byDay;
    if (days.isEmpty) return const SizedBox.shrink();
    final maxV = days
        .map((d) => d.income > d.spent ? d.income : d.spent)
        .fold<int>(1, (a, b) => a > b ? a : b);
    final showLabels = days.length <= 14;
    return _glassCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text('Cash flow', style: elevateTitle(size: 15)),
            const Spacer(),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
              color: PesaColors.emerald, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
            Text('In', style: elevateBody(size: 11, color: PesaColors.textMuted)),
            const SizedBox(width: 10),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
              color: PesaColors.coral, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
            Text('Out',
                style: elevateBody(size: 11, color: PesaColors.textMuted)),
          ]),
          const SizedBox(height: 14),
          SizedBox(
            height: 96,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final d in days)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: FractionallySizedBox(
                                    heightFactor:
                                        (d.income / maxV).clamp(0.02, 1.0),
                                    alignment: Alignment.bottomCenter,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: PesaColors.emerald
                                            .withValues(alpha: 0.85),
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 1),
                                Expanded(
                                  child: FractionallySizedBox(
                                    heightFactor:
                                        (d.spent / maxV).clamp(0.02, 1.0),
                                    alignment: Alignment.bottomCenter,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: PesaColors.coral
                                            .withValues(alpha: 0.85),
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (showLabels) ...[
                            const SizedBox(height: 4),
                            Text(
                              'MTWTFSS'[d.day.weekday - 1],
                              style: elevateBody(
                                  size: 9, color: PesaColors.textMuted),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _needsPurposeBanner(int count) {
    if (count <= 0) return const SizedBox.shrink();
    final sample = _txs.where((t) => t.needsReview).take(2).map((t) => t.party);
    final names = sample.join(', ');
    final more = count > 2 ? ' +${count - 2}' : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            final pending = await store.pendingReview();
            if (pending.isNotEmpty && mounted) {
              await _classifyQueue(pending);
            }
          },
          child: Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
              color: PesaColors.amber,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  count == 1
                      ? '1 payment still needs a purpose'
                      : '$count untagged · $names$more',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: elevateBody(size: 13, color: PesaColors.textMuted),
                ),
              ),
              Text(
                'Sort',
                style: elevateBody(
                  size: 13,
                  weight: FontWeight.w700,
                  color: PesaColors.brand,
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  size: 18, color: PesaColors.brand),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String title, {String? subtitle, Widget? trailing}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: elevateTitle(size: 17)),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(subtitle,
                    style: elevateBody(size: 12, color: PesaColors.textMuted)),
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
    return _glassCard(
      margin: margin ?? const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _sectionTitle(title, subtitle: subtitle, trailing: trailing),
        const SizedBox(height: 14),
        child,
      ]),
    );
  }

  Widget _compareCard(Insights r) {
    Widget row(String label, int current, int previous, int pct) {
      final barMax = [current, previous, 1].reduce((a, b) => a > b ? a : b);
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(label,
                  style: elevateBody(weight: FontWeight.w600)),
            ),
            _delta(pct, invert: label.contains('out')),
          ]),
          const SizedBox(height: 6),
          Text('${_span.label}  ${ksh(current)}',
              style: elevateBody(size: 12, color: PesaColors.textMuted)),
          const SizedBox(height: 2),
          Text('Previous  ${ksh(previous)}',
              style: elevateBody(size: 12, color: PesaColors.textMuted)),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (current / barMax).clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: PesaColors.surface2,
              color: PesaColors.lime,
            ),
          ),
        ]),
      );
    }

    return _sectionCard(
      title: 'Comparison',
      subtitle: 'vs previous ${_span.label.toLowerCase()}',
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
        ? PesaColors.coral
        : (budget != null && value >= 0.8 ? PesaColors.amber : purposeColor(name));
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            margin: const EdgeInsets.only(right: 10),
            decoration: BoxDecoration(
              color: purposeColor(name).withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(_categoryIcon(name),
                size: 18, color: purposeColor(name)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(name,
                        style: elevateBody(weight: FontWeight.w700)),
                  ),
                  Text(ksh(used),
                      style: elevateBody(
                          weight: FontWeight.w800,
                          color: over ? PesaColors.coral : PesaColors.text)),
                ]),
                if (budget != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 5),
                    child: Text(
                      over
                          ? 'Over by ${ksh(used - budget)}'
                          : '${(value * 100).round()}% of ${ksh(budget)}',
                      style: elevateBody(
                          size: 11,
                          color: over
                              ? PesaColors.coral
                              : PesaColors.textMuted),
                    ),
                  )
                else
                  const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: value,
                    minHeight: 6,
                    backgroundColor: PesaColors.surface2,
                    color: barColor,
                  ),
                ),
              ],
            ),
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
    final pendingCount = _txs.where((t) => t.needsReview).length;
    final empty = r.income == 0 && r.spent == 0;

    return MistBackground(
      child: ListView(
        padding: const EdgeInsets.only(bottom: 110),
        children: [
          _periodChips(),
          _glassCard(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Text('M-Pesa balance', style: elevateLabel()),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: PesaColors.emerald.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('Live',
                        style: elevateBody(
                            size: 10,
                            weight: FontWeight.w700,
                            color: PesaColors.emerald)),
                  ),
                ]),
                const SizedBox(height: 8),
                Text(
                  r.latestBalance == null ? '—' : ksh(r.latestBalance!),
                  style: elevateDisplay(size: 40),
                ),
                const SizedBox(height: 6),
                Text(
                  'For ${_span.label.toLowerCase()}',
                  style: elevateBody(size: 12, color: PesaColors.textMuted),
                ),
              ],
            ),
          ),
          _needsPurposeBanner(pendingCount),
          if (_todaysWin != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TodaysWinChip(
                  win: _todaysWin!,
                  onTap: () => _openPlan(PlanSegment.goals),
                  onDismiss: () async {
                    await store.dismissWin(_todaysWin!.id);
                    await _load();
                  },
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(children: [
              _bentoTile(
                label: 'In',
                value: ksh(r.income),
                accent: PesaColors.emerald,
                icon: Icons.south_west_rounded,
                delta: _delta(r.incomeChangePct),
              ),
              const SizedBox(width: 8),
              _bentoTile(
                label: 'Out',
                value: ksh(r.spent),
                accent: PesaColors.coral,
                icon: Icons.north_east_rounded,
                delta: _delta(r.spendChangePct, invert: true),
              ),
              const SizedBox(width: 8),
              _bentoTile(
                label: 'Net',
                value: ksh(r.net),
                accent: r.net >= 0 ? PesaColors.limeDeep : PesaColors.coral,
                icon: Icons.drag_handle_rounded,
                delta: Text(
                  r.net >= 0 ? '▲' : '▼',
                  style: elevateBody(
                    size: 11,
                    weight: FontWeight.w700,
                    color: r.net >= 0 ? PesaColors.emerald : PesaColors.coral,
                  ),
                ),
              ),
            ]),
          ),
          if (_goals.any((g) => g.isMain))
            MainGoalCard(
              goal: _goals.firstWhere((g) => g.isMain),
              contributed: _goalContributed[
                      _goals.firstWhere((g) => g.isMain).id] ??
                  0,
              onTap: () async {
                final g = _goals.firstWhere((g) => g.isMain);
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => GoalDetailPage(
                      store: store,
                      goalId: g.id,
                      txs: _txs,
                    ),
                  ),
                );
                await _load();
              },
            ),
          if (!empty) _cashFlowChart(r),
          if (empty)
            _glassCard(
              padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
              child: Column(children: [
                Icon(Icons.show_chart_rounded,
                    size: 36,
                    color: PesaColors.textMuted.withValues(alpha: 0.5)),
                const SizedBox(height: 12),
                Text('Nothing yet', style: elevateTitle(size: 16)),
                const SizedBox(height: 6),
                Text(
                  'New M-PESA payments will appear here as they arrive.',
                  textAlign: TextAlign.center,
                  style: elevateBody(size: 13, color: PesaColors.textMuted),
                ),
              ]),
            ),
          if (r.previousIncome > 0 || r.previousSpent > 0) _compareCard(r),
          if (r.advice.isNotEmpty)
            _sectionCard(
              title: 'Notes',
              trailing: Text('Insights',
                  style: elevateBody(size: 12, color: PesaColors.onCta)),
              child: Column(
                children: [
                  for (final a in r.advice.take(4))
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: PesaColors.brand.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(a, style: elevateBody(size: 13, height: 1.35)),
                    ),
                ],
              ),
            ),
          if (cats.isNotEmpty)
            _sectionCard(
              title: 'Where it goes',
              trailing: TextButton(
                onPressed: () => _openPlan(PlanSegment.purposes),
                child: Text('See all',
                    style: elevateBody(
                        size: 12,
                        weight: FontWeight.w700,
                        color: PesaColors.onCta)),
              ),
              child: Column(children: [
                for (var i = 0; i < cats.take(5).length; i++)
                  _categoryBar(
                    cats[i].key,
                    cats[i].value,
                    _budgets[cats[i].key],
                    r.spent,
                    index: i,
                  ),
              ]),
            ),
        ],
      ),
    );
  }

  Widget _history() {
    var items = filterTx(_txs, _span, query: _query);
    items = switch (_activityFilter) {
      'needs' => items.where((t) => t.needsReview).toList(),
      'in' => items.where((t) => t.type == TxType.income).toList(),
      'out' => items
          .where((t) =>
              t.type == TxType.expense || t.type == TxType.withdrawal)
          .toList(),
      _ => items,
    };

    // Group by day
    final groups = <DateTime, List<Tx>>{};
    for (final t in items) {
      final d = DateTime(t.time.year, t.time.month, t.time.day);
      groups.putIfAbsent(d, () => []).add(t);
    }
    final days = groups.keys.toList()..sort((a, b) => b.compareTo(a));

    Widget filterChip(String id, String label) {
      final selected = _activityFilter == id;
      final amber = id == 'needs';
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Material(
          color: selected
              ? (amber ? PesaColors.amber.withValues(alpha: 0.18) : PesaColors.lime)
              : PesaColors.surface,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            onTap: () => setState(() => _activityFilter = id),
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                label,
                style: elevateBody(
                  size: 12,
                  weight: FontWeight.w700,
                  color: selected
                      ? (amber ? PesaColors.amber : PesaColors.onChipSelected)
                      : (amber ? PesaColors.amber : PesaColors.textMuted),
                ),
              ),
            ),
          ),
        ),
      );
    }

    String dayLabel(DateTime d) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      if (d == today) return 'Today';
      if (d == today.subtract(const Duration(days: 1))) return 'Yesterday';
      return '${d.day}/${d.month}/${d.year}';
    }

    int dayOut(List<Tx> list) => list.fold(0, (s, t) {
          final spend = t.type == TxType.expense || t.type == TxType.withdrawal;
          return s + (spend ? t.amount : 0) + t.fee;
        });

    return MistBackground(
      child: Column(children: [
        _periodChips(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            style: elevateBody(weight: FontWeight.w600),
            decoration: InputDecoration(
              hintText: 'Search payee or purpose',
              prefixIcon:
                  Icon(Icons.search, color: PesaColors.textMuted),
              filled: true,
              fillColor: PesaColors.surface,
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(children: [
            filterChip('all', 'All'),
            filterChip(
              'needs',
              'Needs purpose · ${_txs.where((t) => t.needsReview).length}',
            ),
            filterChip('in', 'In'),
            filterChip('out', 'Out'),
          ]),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.receipt_long_outlined,
                          size: 40,
                          color: PesaColors.textMuted.withValues(alpha: 0.5)),
                      const SizedBox(height: 12),
                      Text('No transactions in this period',
                          style: elevateTitle(size: 16)),
                      const SizedBox(height: 8),
                      Text(
                        'Try a wider range, or fetch new M-PESA messages.',
                        textAlign: TextAlign.center,
                        style: elevateBody(
                            size: 13, color: PesaColors.textMuted),
                      ),
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: () => _import(),
                        style: FilledButton.styleFrom(
                          backgroundColor: PesaColors.cta,
                          foregroundColor: PesaColors.onCta,
                        ),
                        child: Text('Fetch messages',
                            style: elevateBody(
                                weight: FontWeight.w800,
                                color: PesaColors.onCta)),
                      ),
                    ]),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
                  itemCount: days.length,
                  itemBuilder: (_, di) {
                    final day = days[di];
                    final list = groups[day]!;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
                          child: Row(children: [
                            Text(dayLabel(day),
                                style: elevateBody(
                                    weight: FontWeight.w700, size: 13)),
                            const Spacer(),
                            Text('-${ksh(dayOut(list))}',
                                style: elevateBody(
                                    size: 12, color: PesaColors.textMuted)),
                          ]),
                        ),
                        for (final t in list)
                          _activityRow(t),
                      ],
                    );
                  },
                ),
        ),
      ]),
    );
  }

  Widget _activityRow(Tx t) {
    final sign = switch (t.type) {
      TxType.income => '+',
      TxType.transfer => '',
      _ => '-',
    };
    final color = switch (t.type) {
      TxType.income => PesaColors.emerald,
      TxType.transfer => PesaColors.textMuted,
      _ => PesaColors.text,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: PesaColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            final category = await _pickCategory(selected: t.category);
            if (category == null) return;
            final cat = await _resolveCategoryChoice(category);
            if (cat == null) return;
            await store.setCategory(t, cat);
            await _load();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: t.needsReview
                      ? PesaColors.amber.withValues(alpha: 0.15)
                      : purposeColor(t.category).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                  border: t.needsReview
                      ? Border.all(color: PesaColors.amber, width: 1.2)
                      : null,
                ),
                child: Icon(
                  t.needsReview
                      ? Icons.help_outline
                      : _categoryIcon(t.category),
                  size: 18,
                  color: t.needsReview
                      ? PesaColors.amber
                      : purposeColor(t.category),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.party,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: elevateBody(weight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      t.needsReview
                          ? 'Set purpose'
                          : '${t.category} · ${t.time.hour.toString().padLeft(2, '0')}:${t.time.minute.toString().padLeft(2, '0')}',
                      style: elevateBody(
                        size: 12,
                        color: t.needsReview
                            ? PesaColors.amber
                            : PesaColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Text('$sign${ksh(t.amount)}',
                  style: elevateBody(weight: FontWeight.w800, color: color)),
            ]),
          ),
        ),
      ),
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
    final top = sorted.isEmpty ? null : sorted.first;
    final topPct = (top == null || r.spent == 0)
        ? 0
        : (top.value * 100 / r.spent).round();

    return ListView(
        padding: const EdgeInsets.only(bottom: 110),
        children: [
          _periodChips(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(children: [
              Text('Spend by purpose', style: elevateTitle(size: 17)),
              const Spacer(),
              TextButton.icon(
                onPressed: () async {
                  final name = await _createPurpose();
                  if (name != null) _say('Added “$name”');
                },
                icon: Icon(Icons.add, size: 16, color: PesaColors.brand),
                label: Text('+ New',
                    style: elevateBody(
                        weight: FontWeight.w700, color: PesaColors.brand)),
              ),
            ]),
          ),
          if (sorted.isNotEmpty)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              padding: const EdgeInsets.all(16),
              decoration: _softCard,
              child: Row(children: [
                SizedBox(
                  width: 88,
                  height: 88,
                  child: CustomPaint(
                    painter: _DonutPainter(
                      slices: [
                        for (final e in sorted.take(6))
                          (e.value / (r.spent == 0 ? 1 : r.spent),
                              purposeColor(e.key)),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        ksh(r.spent).replaceFirst('Ksh ', ''),
                        style: elevateTitle(size: 14),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${sorted.length} purposes',
                          style: elevateBody(
                              weight: FontWeight.w700, size: 15)),
                      const SizedBox(height: 6),
                      if (top != null)
                        Text('Top: ${top.key} · $topPct%',
                            style: elevateBody(
                                size: 13, color: PesaColors.textMuted)),
                      const SizedBox(height: 4),
                      Text('${ksh(r.spent)} out',
                          style: elevateBody(
                              size: 12, color: PesaColors.textMuted)),
                    ],
                  ),
                ),
              ]),
            ),
          if (sorted.isEmpty)
            Padding(
              padding: const EdgeInsets.all(28),
              child: Text(
                'Import M-PESA messages or add cash out to see a breakdown.',
                textAlign: TextAlign.center,
                style: elevateBody(color: PesaColors.textMuted),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final e in sorted)
                    SizedBox(
                      width: (MediaQuery.of(context).size.width - 42) / 2,
                      child: _purposeTile(
                        e.key,
                        e.value,
                        _budgets[e.key],
                        items
                            .where((x) =>
                                x.category == e.key &&
                                (x.type == TxType.expense ||
                                    x.type == TxType.withdrawal ||
                                    x.fee > 0))
                            .toList(),
                      ),
                    ),
                ],
              ),
            ),
          if (_customCats.isNotEmpty) ...[
            const SizedBox(height: 16),
            _sectionCard(
              title: 'Your purposes',
              subtitle: 'Tap a name to rename it',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final name in _customCats)
                    ActionChip(
                      avatar: Icon(Icons.edit_outlined,
                          size: 14, color: PesaColors.brand),
                      label: Text(name,
                          style: elevateBody(weight: FontWeight.w600)),
                      backgroundColor: PesaColors.surface2,
                      onPressed: () => _renamePurpose(name),
                    ),
                ],
              ),
            ),
          ],
        ],
    );
  }

  Widget _purposeTile(
      String name, int used, int? budget, List<Tx> txs) {
    final expanded = _expandedCategory == name;
    final max = budget ?? (used == 0 ? 1 : used);
    final value = budget == null ? 0.0 : (used / max).clamp(0.0, 1.0);
    return Material(
      color: PesaColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => setState(() {
          _expandedCategory = expanded ? null : name;
        }),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: purposeColor(name).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(_categoryIcon(name),
                      size: 16, color: purposeColor(name)),
                ),
                const Spacer(),
                InkWell(
                  onTap: () => _renamePurpose(name),
                  child: Icon(Icons.edit_outlined,
                      size: 14, color: PesaColors.textMuted),
                ),
              ]),
              const SizedBox(height: 10),
              Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: elevateBody(weight: FontWeight.w700, size: 13)),
              const SizedBox(height: 4),
              Text(ksh(used), style: elevateTitle(size: 16)),
              if (budget != null) ...[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: value,
                    minHeight: 4,
                    backgroundColor: PesaColors.surface2,
                    color: value > 1
                        ? PesaColors.coral
                        : purposeColor(name),
                  ),
                ),
                const SizedBox(height: 4),
                Text('${(value * 100).round()}% of ${ksh(budget)}',
                    style: elevateBody(
                        size: 10, color: PesaColors.textMuted)),
              ],
              if (expanded) ...[
                const SizedBox(height: 10),
                Text('Tap a payment to remove or move it',
                    style:
                        elevateBody(size: 10, color: PesaColors.textMuted)),
                for (final t in txs)
                  InkWell(
                    onTap: () => _removeTxFromPurpose(t, name),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        Expanded(
                          child: Text(t.party,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: elevateBody(size: 12)),
                        ),
                        Text(ksh(t.amount + t.fee),
                            style: elevateBody(
                                size: 12, weight: FontWeight.w700)),
                        const SizedBox(width: 4),
                        Icon(Icons.close,
                            size: 14, color: PesaColors.textMuted),
                      ]),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _budgetsTab() {
    final span = _budgetPeriod == BudgetPeriod.week
        ? DateSpan.forPreset(PeriodPreset.week)
        : DateSpan.forPreset(PeriodPreset.month);
    final r = analyse(_txs, span, _budgets,
        periodLabel: _budgetPeriod == BudgetPeriod.week ? 'week' : 'month');
    final totalBudget =
        _budgets.values.fold<int>(0, (a, b) => a + b);
    final usedOfBudgeted = _budgets.keys.fold<int>(
        0, (a, k) => a + (r.byCategory[k] ?? 0));
    final pct = totalBudget == 0
        ? 0.0
        : (usedOfBudgeted / totalBudget).clamp(0.0, 1.5);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: PesaColors.surface,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(children: [
            Expanded(child: _budgetToggle('Weekly', BudgetPeriod.week)),
            Expanded(child: _budgetToggle('Monthly', BudgetPeriod.month)),
          ]),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: _softCard,
          child: Row(children: [
            SizedBox(
              width: 84,
              height: 84,
              child: CustomPaint(
                painter: _RingPainter(
                  progress: pct.clamp(0.0, 1.0),
                  color: pct > 1
                      ? PesaColors.coral
                      : (pct >= 0.8
                          ? PesaColors.amber
                          : PesaColors.brand),
                ),
                child: Center(
                  child: Text('${(pct * 100).round()}%',
                      style: elevateTitle(size: 14)),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _budgetPeriod == BudgetPeriod.week
                        ? 'Weekly budget used'
                        : 'Monthly budget used',
                    style: elevateBody(weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    totalBudget == 0
                        ? 'No budgets set yet'
                        : pct > 1
                            ? 'Over by ${ksh(usedOfBudgeted - totalBudget)}'
                            : '${ksh(totalBudget - usedOfBudgeted)} remaining',
                    style: elevateBody(
                        size: 13, color: PesaColors.textMuted),
                  ),
                ],
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        _sectionCard(
          margin: EdgeInsets.zero,
          title:
              '${_budgetPeriod == BudgetPeriod.week ? 'Weekly' : 'Monthly'} budgets',
          subtitle:
              'Limits for ${_budgetPeriod == BudgetPeriod.week ? 'this week' : 'this month'}',
          child: Column(children: [
            if (_budgets.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No budgets yet. Add one for a purpose you care about.',
                  style: elevateBody(color: PesaColors.textMuted),
                ),
              ),
            for (final e in _budgets.entries)
              _categoryBar(
                  e.key, r.byCategory[e.key] ?? 0, e.value, r.spent),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _setBudget,
                style: FilledButton.styleFrom(
                  backgroundColor: PesaColors.cta,
                  foregroundColor: PesaColors.onCta,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                icon: Icon(Icons.add),
                label: Text('Set a budget',
                    style: elevateBody(
                        weight: FontWeight.w800,
                        color: PesaColors.onCta)),
              ),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _budgetToggle(String label, BudgetPeriod period) {
    final selected = _budgetPeriod == period;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        setState(() => _budgetPeriod = period);
        await _load();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: selected ? PesaColors.chipSelected : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: elevateBody(
            weight: FontWeight.w800,
            color: selected ? PesaColors.onChipSelected : PesaColors.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _floatingNav() {
    Widget item(int i, IconData icon, String label) {
      final selected = _tab == i;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          child: ElevatePressable(
            onPressed: () => setState(() => _tab = i),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: ElevateTouch.min),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon,
                      size: 22,
                      color: selected ? PesaColors.brand : PesaColors.textMuted),
                  const SizedBox(height: ElevateSpace.xxs),
                  Text(label,
                      style: elevateBody(
                        size: ElevateType.labelSm,
                        weight: selected ? FontWeight.w700 : FontWeight.w500,
                        color:
                            selected ? PesaColors.brand : PesaColors.textMuted,
                      )),
                  AnimatedOpacity(
                    duration: ElevateMotion.d(context, ElevateMotion.color),
                    curve: ElevateMotion.c(context),
                    opacity: selected ? 1 : 0,
                    child: Container(
                      margin: const EdgeInsets.only(top: 2),
                      height: 3,
                      width: 18,
                      decoration: BoxDecoration(
                        color: PesaColors.brand,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(ElevateSpace.md, 0, ElevateSpace.md, ElevateSpace.sm),
        child: SizedBox(
          height: 72,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              GlassPanel(
                margin: EdgeInsets.zero,
                padding: EdgeInsets.zero,
                borderRadius: ElevateRadii.pillAll,
                opacity: 0.72,
                blur: 22,
                child: SizedBox(
                  height: 64,
                  child: Row(children: [
                    item(0, Icons.home_rounded, 'Home'),
                    item(1, Icons.bar_chart_rounded, 'Activity'),
                    const SizedBox(width: 56),
                    item(2, Icons.flag_rounded, 'Plan'),
                    item(3, Icons.people_alt_outlined, 'Together'),
                  ]),
                ),
              ),
              Positioned(
                top: 0,
                child: Tooltip(
                  message: 'Add cash',
                  child: ElevatePressable(
                    onPressed: _addCash,
                    semanticLabel: 'Add cash',
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: PesaColors.cta,
                        boxShadow: ElevateShadows.fab(PesaColors.cta),
                      ),
                      child: Icon(Icons.add, color: PesaColors.onCta, size: 28),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PesaColors.voidBg,
      extendBody: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Image.asset(
          'assets/brand/dashboard_header.png',
          height: 36,
          fit: BoxFit.contain,
          alignment: Alignment.centerLeft,
          errorBuilder: (_, __, ___) => Text('elevate',
              style: elevateTitle(size: 20, color: PesaColors.brand)),
        ),
        actions: [
          _roundAction(
            icon: PesaColors.isDark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
            tooltip: PesaColors.isDark ? 'Light mode' : 'Dark mode',
            onPressed: () async {
              await elevateAppKey.currentState?.toggleTheme();
              if (mounted) setState(() {});
            },
          ),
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
              icon: Icons.person_outline,
              tooltip: 'Settings',
              onPressed: _settings,
            ),
          ),
        ],
      ),
      body: switch (_tab) {
        0 => _overview(),
        1 => _history(),
        2 => PlanTab(
            segment: _planSegment,
            onSegment: (s) => setState(() => _planSegment = s),
            budgets: _budgetsTab(),
            purposes: _categoriesTab(),
            goals: GoalsPanel(
              goals: _goals,
              contributed: _goalContributed,
              store: store,
              txs: _txs,
              onChanged: () => _load(),
            ),
          ),
        _ => TogetherTab(
            store: store,
            txs: _txs,
            goals: _goals,
            contributed: _goalContributed,
            onOpenAccount: _settings,
          ),
      },
      bottomNavigationBar: _floatingNav(),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<(double, Color)> slices;
  _DonutPainter({required this.slices});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;
    final stroke = radius * 0.28;
    final rect = Rect.fromCircle(center: center, radius: radius - stroke / 2);
    var start = -1.5708;
    final bg = Paint()
      ..color = PesaColors.surface2
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, 6.2832, false, bg);
    for (final (frac, color) in slices) {
      final sweep = frac.clamp(0.0, 1.0) * 6.2832;
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = stroke;
      canvas.drawArc(rect, start, sweep, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) => true;
}

class _RingPainter extends CustomPainter {
  final double progress;
  final Color color;
  _RingPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;
    final stroke = 8.0;
    final rect = Rect.fromCircle(center: center, radius: radius - stroke / 2);
    final bg = Paint()
      ..color = PesaColors.surface2
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final fg = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, 6.2832, false, bg);
    canvas.drawArc(rect, -1.5708, progress * 6.2832, false, fg);
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
