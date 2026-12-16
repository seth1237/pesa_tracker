import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'db.dart';
import 'insights.dart';
import 'models.dart';
import 'theme.dart';
import 'wins.dart';

class GoalRing extends StatelessWidget {
  final double progress;
  final double size;
  final Widget? child;
  final Color? color;

  const GoalRing({
    super.key,
    required this.progress,
    this.size = 72,
    this.child,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ??
        (progress >= 1
            ? PesaColors.emerald
            : progress >= 0.75
                ? PesaColors.limeDeep
                : PesaColors.brand);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: GoalRingPainter(progress: progress.clamp(0.0, 1.0), color: c),
        child: Center(child: child),
      ),
    );
  }
}

class GoalRingPainter extends CustomPainter {
  final double progress;
  final Color color;
  GoalRingPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final stroke = size.shortestSide * 0.1;
    final radius = size.shortestSide / 2;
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
  bool shouldRepaint(covariant GoalRingPainter old) =>
      old.progress != progress || old.color != color;
}

class GoalsPanel extends StatelessWidget {
  final List<Goal> goals;
  final Map<String, int> contributed;
  final VoidCallback onChanged;
  final Store store;
  final List<Tx> txs;

  const GoalsPanel({
    super.key,
    required this.goals,
    required this.contributed,
    required this.onChanged,
    required this.store,
    required this.txs,
  });

  @override
  Widget build(BuildContext context) {
    final active = goals.where((g) => !g.closed).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
      children: [
        Row(children: [
          Text('Goals', style: elevateTitle(size: 17)),
          const Spacer(),
          TextButton.icon(
            onPressed: active.length >= 5
                ? null
                : () async {
                    final created = await showGoalEditor(
                      context,
                      store: store,
                      activeCount: active.length,
                    );
                    if (created != null) onChanged();
                  },
            icon: Icon(Icons.add, size: 16, color: PesaColors.brand),
            label: Text('+ New',
                style: elevateBody(
                    weight: FontWeight.w700, color: PesaColors.brand)),
          ),
        ]),
        Text(
          active.isEmpty
              ? 'Save toward something that matters. Progress is tracked — money stays put.'
              : '${active.length}/5 active · pick one main for Home',
          style: elevateBody(size: 12, color: PesaColors.textMuted),
        ),
        const SizedBox(height: 14),
        if (active.isEmpty)
          ElevateSurface(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
            child: Column(children: [
              Icon(Icons.flag_rounded,
                  size: 36,
                  color: PesaColors.textMuted.withValues(alpha: 0.5)),
              const SizedBox(height: 12),
              Text('No goals yet', style: elevateTitle(size: 16)),
              const SizedBox(height: 6),
              Text(
                'Create a goal for a trip, gadget, or emergency fund.',
                textAlign: TextAlign.center,
                style: elevateBody(size: 13, color: PesaColors.textMuted),
              ),
            ]),
          )
        else
          for (final g in active) ...[
            _GoalCard(
              goal: g,
              contributed: contributed[g.id] ?? 0,
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => GoalDetailPage(
                      store: store,
                      goalId: g.id,
                      txs: txs,
                    ),
                  ),
                );
                onChanged();
              },
            ),
            const SizedBox(height: 10),
          ],
        const SizedBox(height: 8),
        Text('Wins & badges', style: elevateTitle(size: 15)),
        const SizedBox(height: 8),
        FutureBuilder(
          future: Future.wait([
            refreshStreak(store),
            store.achievements(),
          ]),
          builder: (context, snap) {
            if (!snap.hasData) {
              return const SizedBox(height: 40);
            }
            final streak =
                snap.data![0] as ({int current, int best, bool restAvailable});
            final ach = snap.data![1] as List<Achievement>;
            final unlocked = ach.map((a) => a.badgeKey).toSet();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StreakStrip(
                  current: streak.current,
                  best: streak.best,
                  restAvailable: streak.restAvailable,
                  onRest: () async {
                    await useRestWeek(store);
                    onChanged();
                  },
                ),
                const SizedBox(height: 12),
                BadgeGrid(unlocked: unlocked),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _GoalCard extends StatelessWidget {
  final Goal goal;
  final int contributed;
  final VoidCallback onTap;

  const _GoalCard({
    required this.goal,
    required this.contributed,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = goal.progressOf(contributed);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: ElevateSurface(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            GoalRing(
              progress: p,
              size: 64,
              child: Text('${(p * 100).round()}%',
                  style: elevateBody(size: 11, weight: FontWeight.w800)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(goal.name,
                          style: elevateBody(weight: FontWeight.w800, size: 15)),
                    ),
                    if (goal.isMain)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: PesaColors.brand.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text('Main',
                            style: elevateBody(
                                size: 10,
                                weight: FontWeight.w700,
                                color: PesaColors.brand)),
                      ),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                    '${ksh(contributed)} of ${ksh(goal.targetCents)}',
                    style: elevateBody(size: 12, color: PesaColors.textMuted),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _sourceLabel(goal),
                    style: elevateBody(size: 11, color: PesaColors.textMuted),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: PesaColors.textMuted),
          ]),
        ),
      ),
    );
  }
}

String _sourceLabel(Goal g) => switch (g.source) {
      GoalSource.savings => 'From Savings tags',
      GoalSource.payee => g.payee == null ? 'Matched payee' : 'Payee · ${g.payee}',
      GoalSource.manual => 'Manual progress',
    };

class MainGoalCard extends StatelessWidget {
  final Goal goal;
  final int contributed;
  final VoidCallback onTap;

  const MainGoalCard({
    super.key,
    required this.goal,
    required this.contributed,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = goal.progressOf(contributed);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: ElevateSurface(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            GoalRing(
              progress: p,
              size: 70,
              child: Text('${(p * 100).round()}%',
                  style: elevateBody(size: 12, weight: FontWeight.w800)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Main goal', style: elevateLabel()),
                  const SizedBox(height: 4),
                  Text(goal.name, style: elevateTitle(size: 16)),
                  const SizedBox(height: 4),
                  Text(
                    '${ksh(contributed)} / ${ksh(goal.targetCents)}',
                    style: elevateBody(size: 12, color: PesaColors.textMuted),
                  ),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class GoalDetailPage extends StatefulWidget {
  final Store store;
  final String goalId;
  final List<Tx> txs;

  const GoalDetailPage({
    super.key,
    required this.store,
    required this.goalId,
    required this.txs,
  });

  @override
  State<GoalDetailPage> createState() => _GoalDetailPageState();
}

class _GoalDetailPageState extends State<GoalDetailPage> {
  Goal? _goal;
  int _cents = 0;
  List<GoalContribution> _contribs = [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    await syncGoalProgress(widget.store, widget.txs);
    final g = await widget.store.goalById(widget.goalId);
    if (g == null) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final c = await widget.store.contributedCents(g.id);
    final list = await widget.store.contributionsFor(g.id);
    if (!mounted) return;
    setState(() {
      _goal = g;
      _cents = c;
      _contribs = list;
    });
    if (!g.closed && g.progressOf(c) >= 1.0) {
      await _celebrate(g);
    }
  }

  Future<void> _celebrate(Goal g) async {
    final shown = await widget.store.get('celebrated_${g.id}');
    if (shown == '1') return;
    await widget.store.set('celebrated_${g.id}', '1');
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => GoalCelebrationPage(goal: g),
      ),
    );
  }

  Future<void> _addManual() async {
    final g = _goal;
    if (g == null) return;
    final ctrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      sheetAnimationStyle: elevateSheetStyle(context),
      isScrollControlled: true,
      backgroundColor: PesaColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final pad = MediaQuery.of(ctx).viewInsets.bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + pad),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Log progress', style: elevateTitle(size: 18)),
              const SizedBox(height: 6),
              Text(
                'This does not move money — it only tracks progress.',
                style: elevateBody(size: 12, color: PesaColors.textMuted),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: ctrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Amount (Ksh)',
                  prefixText: 'Ksh ',
                ),
                autofocus: true,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: FilledButton.styleFrom(
                  backgroundColor: PesaColors.cta,
                  foregroundColor: PesaColors.onCta,
                ),
                child: Text('Add',
                    style: elevateBody(
                        weight: FontWeight.w800, color: PesaColors.onCta)),
              ),
            ],
          ),
        );
      },
    );
    if (ok != true) return;
    final shillings = int.tryParse(ctrl.text.trim()) ?? 0;
    if (shillings <= 0) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await widget.store.addContribution(GoalContribution(
      id: 'gc-manual-$now',
      goalId: g.id,
      amountCents: shillings * 100,
      timeMs: now,
      kind: GoalContributionKind.manual,
      note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
    ));
    await _checkMilestones();
    await _reload();
  }

  Future<void> _checkMilestones() async {
    final g = _goal;
    if (g == null) return;
    // reuse wins helper via sync
    await syncGoalProgress(widget.store, widget.txs);
  }

  @override
  Widget build(BuildContext context) {
    final g = _goal;
    return Scaffold(
      backgroundColor: PesaColors.voidBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(g?.name ?? 'Goal', style: elevateTitle(size: 18)),
        actions: [
          if (g != null)
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'main') {
                  await widget.store.setMainGoal(g.id);
                  await _reload();
                } else if (v == 'edit') {
                  await showGoalEditor(context,
                      store: widget.store, existing: g, activeCount: 0);
                  await _reload();
                } else if (v == 'close') {
                  await widget.store.closeGoal(g.id);
                  if (!mounted) return;
                  Navigator.of(this.context).pop();
                } else if (v == 'delete') {
                  await widget.store.deleteGoal(g.id);
                  if (!mounted) return;
                  Navigator.of(this.context).pop();
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'main', child: Text('Set as main')),
                const PopupMenuItem(value: 'edit', child: Text('Edit')),
                const PopupMenuItem(value: 'close', child: Text('Mark complete')),
                const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
        ],
      ),
      body: g == null
          ? const Center(child: CircularProgressIndicator())
          : MistBackground(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                children: [
                  ElevateSurface(
                    margin: EdgeInsets.zero,
                    padding: const EdgeInsets.all(20),
                    child: Column(children: [
                      GoalRing(
                        progress: g.progressOf(_cents),
                        size: 120,
                        child: Text(
                          '${(g.progressOf(_cents) * 100).round()}%',
                          style: elevateTitle(size: 22),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text('${ksh(_cents)} of ${ksh(g.targetCents)}',
                          style: elevateTitle(size: 16)),
                      const SizedBox(height: 6),
                      Text(_sourceLabel(g),
                          style: elevateBody(
                              size: 12, color: PesaColors.textMuted)),
                      if (g.dueMs != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Due ${_fmtDate(DateTime.fromMillisecondsSinceEpoch(g.dueMs!))}',
                          style: elevateBody(
                              size: 12, color: PesaColors.textMuted),
                        ),
                      ],
                    ]),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _addManual,
                      style: FilledButton.styleFrom(
                        backgroundColor: PesaColors.cta,
                        foregroundColor: PesaColors.onCta,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      icon: const Icon(Icons.add),
                      label: Text('Log progress',
                          style: elevateBody(
                              weight: FontWeight.w800,
                              color: PesaColors.onCta)),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text('History', style: elevateTitle(size: 15)),
                  const SizedBox(height: 8),
                  if (_contribs.isEmpty)
                    Text('No progress logged yet.',
                        style:
                            elevateBody(size: 13, color: PesaColors.textMuted))
                  else
                    for (final c in _contribs)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: ElevateSurface(
                          margin: EdgeInsets.zero,
                          padding: const EdgeInsets.all(12),
                          child: Row(children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    c.note?.isNotEmpty == true
                                        ? c.note!
                                        : c.kind.name,
                                    style: elevateBody(weight: FontWeight.w700),
                                  ),
                                  Text(
                                    _fmtDate(
                                        DateTime.fromMillisecondsSinceEpoch(
                                            c.timeMs)),
                                    style: elevateBody(
                                        size: 11,
                                        color: PesaColors.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            Text(ksh(c.amountCents),
                                style: elevateBody(weight: FontWeight.w800)),
                          ]),
                        ),
                      ),
                ],
              ),
            ),
    );
  }
}

String _fmtDate(DateTime d) => '${d.day}/${d.month}/${d.year}';

class GoalCelebrationPage extends StatelessWidget {
  final Goal goal;
  const GoalCelebrationPage({super.key, required this.goal});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PesaColors.voidBg,
      body: MistBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              children: [
                const Spacer(),
                GoalRing(
                  progress: 1,
                  size: 140,
                  child: Icon(Icons.check_rounded,
                      size: 48, color: PesaColors.emerald),
                ),
                const SizedBox(height: 28),
                Text('Goal reached', style: elevateDisplay(size: 32)),
                const SizedBox(height: 10),
                Text(
                  goal.name,
                  textAlign: TextAlign.center,
                  style: elevateTitle(size: 20),
                ),
                const SizedBox(height: 8),
                Text(
                  ksh(goal.targetCents),
                  style: elevateBody(
                      size: 16,
                      weight: FontWeight.w700,
                      color: PesaColors.brand),
                ),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: PesaColors.cta,
                      foregroundColor: PesaColors.onCta,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text('Nice',
                        style: elevateBody(
                            weight: FontWeight.w800,
                            color: PesaColors.onCta)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<Goal?> showGoalEditor(
  BuildContext context, {
  required Store store,
  Goal? existing,
  required int activeCount,
}) async {
  if (existing == null && activeCount >= 5) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('You can have up to 5 active goals.')),
    );
    return null;
  }

  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final targetCtrl = TextEditingController(
    text: existing == null
        ? ''
        : (existing.targetCents / 100).round().toString(),
  );
  final payeeCtrl = TextEditingController(text: existing?.payee ?? '');
  var source = existing?.source ?? GoalSource.manual;
  var makeMain = existing?.isMain ?? false;
  DateTime? due = existing?.dueMs == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(existing!.dueMs!);

  final result = await showModalBottomSheet<Goal>(
    context: context,
    sheetAnimationStyle: elevateSheetStyle(context),
    isScrollControlled: true,
    backgroundColor: PesaColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setLocal) {
        final pad = MediaQuery.of(ctx).viewInsets.bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + pad),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(existing == null ? 'New goal' : 'Edit goal',
                    style: elevateTitle(size: 18)),
                const SizedBox(height: 6),
                Text(
                  'Progress is a tracker only — Elevate never moves your money.',
                  style: elevateBody(size: 12, color: PesaColors.textMuted),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Name'),
                  textCapitalization: TextCapitalization.sentences,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: targetCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Target (Ksh)',
                    prefixText: 'Ksh ',
                  ),
                ),
                const SizedBox(height: 14),
                Text('Progress source',
                    style: elevateBody(size: 12, color: PesaColors.textMuted)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final s in GoalSource.values)
                      ChoiceChip(
                        label: Text(switch (s) {
                          GoalSource.savings => 'Savings',
                          GoalSource.payee => 'Payee',
                          GoalSource.manual => 'Manual',
                        }),
                        selected: source == s,
                        onSelected: (_) => setLocal(() => source = s),
                        selectedColor: PesaColors.chipSelected,
                        labelStyle: elevateBody(
                          size: 12,
                          weight: FontWeight.w700,
                          color: source == s
                              ? PesaColors.onChipSelected
                              : PesaColors.text,
                        ),
                      ),
                  ],
                ),
                if (source == GoalSource.payee) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: payeeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Payee / account name',
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Show on Home as main',
                      style: elevateBody(weight: FontWeight.w600)),
                  value: makeMain,
                  activeThumbColor: PesaColors.onCta,
                  activeTrackColor: PesaColors.cta,
                  onChanged: (v) => setLocal(() => makeMain = v),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    due == null ? 'Due date (optional)' : 'Due ${_fmtDate(due!)}',
                    style: elevateBody(),
                  ),
                  trailing: Icon(Icons.calendar_today_outlined,
                      color: PesaColors.textMuted, size: 18),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: due ?? DateTime.now().add(const Duration(days: 30)),
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
                    );
                    if (picked != null) setLocal(() => due = picked);
                  },
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () {
                    final name = nameCtrl.text.trim();
                    final target =
                        (int.tryParse(targetCtrl.text.trim()) ?? 0) * 100;
                    if (name.isEmpty || target <= 0) return;
                    if (source == GoalSource.payee &&
                        payeeCtrl.text.trim().isEmpty) {
                      return;
                    }
                    final now = DateTime.now().millisecondsSinceEpoch;
                    final g = Goal(
                      id: existing?.id ?? 'goal-$now',
                      name: name,
                      targetCents: target,
                      dueMs: due?.millisecondsSinceEpoch,
                      source: source,
                      payee: source == GoalSource.payee
                          ? payeeCtrl.text.trim()
                          : null,
                      isMain: makeMain,
                      closed: existing?.closed ?? false,
                      createdAt: existing?.createdAt ?? now,
                      updatedAt: now,
                    );
                    Navigator.pop(ctx, g);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: PesaColors.cta,
                    foregroundColor: PesaColors.onCta,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(existing == null ? 'Create goal' : 'Save',
                      style: elevateBody(
                          weight: FontWeight.w800, color: PesaColors.onCta)),
                ),
              ],
            ),
          ),
        );
      });
    },
  );

  if (result == null) return null;
  await store.upsertGoal(result);
  if (result.isMain) await store.setMainGoal(result.id);
  await store.unlockBadge('first_goal');
  return result;
}
