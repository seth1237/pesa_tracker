import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auth.dart';
import 'db.dart';
import 'goals.dart';
import 'insights.dart';
import 'models.dart';
import 'partners.dart';
import 'theme.dart';

class PartnersPanel extends StatefulWidget {
  final Store store;
  final List<Tx> txs;
  final List<Goal> goals;
  final Map<String, int> contributed;
  final VoidCallback? onSignedOutHint;

  const PartnersPanel({
    super.key,
    required this.store,
    required this.txs,
    required this.goals,
    required this.contributed,
    this.onSignedOutHint,
  });

  @override
  State<PartnersPanel> createState() => _PartnersPanelState();
}

class _PartnersPanelState extends State<PartnersPanel> {
  late final PartnersApi _api = PartnersApi(widget.store);
  List<Partnership> _items = [];
  bool _loading = true;
  String? _error;
  bool _signedIn = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final session = await loadSession(widget.store);
    if (session == null) {
      if (!mounted) return;
      setState(() {
        _signedIn = false;
        _items = [];
        _loading = false;
      });
      return;
    }
    try {
      final list = await _api.cachedOrFetch();
      await syncPartnerSnapshots(
        widget.store,
        widget.txs,
        widget.goals,
        widget.contributed,
      );
      if (!mounted) return;
      setState(() {
        _signedIn = true;
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _signedIn = true;
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _invite() async {
    final created = await showPartnerInviteSheet(context, api: _api);
    if (created != null) await _reload();
  }

  Future<void> _join() async {
    final ok = await showPartnerJoinSheet(context, api: _api);
    if (ok == true) await _reload();
  }

  Future<void> _revoke(Partnership p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Revoke invite?', style: elevateTitle(size: 18)),
        content: Text(
          p.inviteEmail != null && p.inviteEmail!.isNotEmpty
              ? 'Cancel the invite to ${p.inviteEmail}? The code and link will stop working.'
              : 'Cancel this invite? The code and link will stop working.',
          style: elevateBody(size: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Keep',
                style: elevateBody(color: PesaColors.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Revoke',
                style: elevateBody(
                    weight: FontWeight.w800, color: PesaColors.coral)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _api.revokeInvite(p.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invite revoked')),
        );
      }
      await _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(ElevateSpace.md, ElevateSpace.xl, ElevateSpace.md, 110),
        children: const [
          ElevateSkeleton(height: 120),
          SizedBox(height: ElevateSpace.sm),
          ElevateSkeleton(height: 72),
          SizedBox(height: ElevateSpace.sm),
          ElevateSkeleton(height: 72),
        ],
      );
    }
    if (!_signedIn) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 110),
        children: [
          ElevateSurface(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
            child: Column(children: [
              Icon(Icons.people_outline_rounded,
                  size: 44, color: PesaColors.brand.withValues(alpha: 0.7)),
              const SizedBox(height: 16),
              Text('Partners', style: elevateTitle(size: 20)),
              const SizedBox(height: 8),
              Text(
                'Sign in to invite an accountability partner. Payees and balances are never shared.',
                textAlign: TextAlign.center,
                style: elevateBody(size: 13, color: PesaColors.textMuted),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: widget.onSignedOutHint,
                style: FilledButton.styleFrom(
                  backgroundColor: PesaColors.cta,
                  foregroundColor: PesaColors.onCta,
                ),
                child: Text('Open account',
                    style: elevateBody(
                        weight: FontWeight.w800, color: PesaColors.onCta)),
              ),
            ]),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
      children: [
        Row(children: [
          Text('Partners', style: elevateTitle(size: 17)),
          const Spacer(),
          TextButton(
            onPressed: _join,
            child: Text('Join',
                style: elevateBody(
                    weight: FontWeight.w700, color: PesaColors.brand)),
          ),
          TextButton.icon(
            onPressed: _invite,
            icon: Icon(Icons.add, size: 16, color: PesaColors.brand),
            label: Text('Invite',
                style: elevateBody(
                    weight: FontWeight.w700, color: PesaColors.brand)),
          ),
        ]),
        Text(
          'Share goal progress only. Payees, balances and payments stay on your phone.',
          style: elevateBody(size: 12, color: PesaColors.textMuted),
        ),
        const SizedBox(height: 12),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: ElevateSpace.xs),
            child: ElevateErrorBanner(
              message: _error!,
              onRetry: _reload,
            ),
          ),
        Builder(builder: (context) {
          final active = _items
              .where((p) => p.isActive || p.isPaused)
              .toList();
          final sent = _items
              .where((p) => p.isPending && p.role == 'inviter')
              .toList();
          final incoming = _items
              .where((p) => p.isPending && p.role != 'inviter')
              .toList();

          if (active.isEmpty && sent.isEmpty && incoming.isEmpty) {
            return ElevateSurface(
              margin: EdgeInsets.zero,
              padding:
                  const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
              child: Column(children: [
                Icon(Icons.handshake_outlined,
                    size: 36,
                    color: PesaColors.textMuted.withValues(alpha: 0.5)),
                const SizedBox(height: 12),
                Text('No partners yet', style: elevateTitle(size: 16)),
                const SizedBox(height: 6),
                Text(
                  'Invite someone by email. We’ll send the code and link, and you can revoke anytime before they join.',
                  textAlign: TextAlign.center,
                  style: elevateBody(size: 13, color: PesaColors.textMuted),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _invite,
                  style: FilledButton.styleFrom(
                    backgroundColor: PesaColors.cta,
                    foregroundColor: PesaColors.onCta,
                  ),
                  child: Text('Invite a partner',
                      style: elevateBody(
                          weight: FontWeight.w800, color: PesaColors.onCta)),
                ),
              ]),
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (active.isNotEmpty) ...[
                Text('Active', style: elevateTitle(size: 15)),
                const SizedBox(height: 8),
                for (final p in active) ...[
                  _PartnerCard(
                    partnership: p,
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PartnerDetailPage(
                            store: widget.store,
                            api: _api,
                            partnershipId: p.id,
                            txs: widget.txs,
                            goals: widget.goals,
                            contributed: widget.contributed,
                          ),
                        ),
                      );
                      await _reload();
                    },
                  ),
                  const SizedBox(height: 10),
                ],
              ],
              if (sent.isNotEmpty) ...[
                if (active.isNotEmpty) const SizedBox(height: 8),
                Text('Sent invites', style: elevateTitle(size: 15)),
                const SizedBox(height: 4),
                Text(
                  'Waiting for them to join. You can revoke a code anytime.',
                  style: elevateBody(size: 12, color: PesaColors.textMuted),
                ),
                const SizedBox(height: 8),
                for (final p in sent) ...[
                  _SentInviteCard(
                    partnership: p,
                    onRevoke: () => _revoke(p),
                    onOpen: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PartnerDetailPage(
                            store: widget.store,
                            api: _api,
                            partnershipId: p.id,
                            txs: widget.txs,
                            goals: widget.goals,
                            contributed: widget.contributed,
                          ),
                        ),
                      );
                      await _reload();
                    },
                  ),
                  const SizedBox(height: 10),
                ],
              ],
              if (incoming.isNotEmpty) ...[
                if (active.isNotEmpty || sent.isNotEmpty)
                  const SizedBox(height: 8),
                Text('Invites for you', style: elevateTitle(size: 15)),
                const SizedBox(height: 8),
                for (final p in incoming) ...[
                  _PartnerCard(
                    partnership: p,
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PartnerDetailPage(
                            store: widget.store,
                            api: _api,
                            partnershipId: p.id,
                            txs: widget.txs,
                            goals: widget.goals,
                            contributed: widget.contributed,
                          ),
                        ),
                      );
                      await _reload();
                    },
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ],
          );
        }),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    SharingCentrePage(store: widget.store, api: _api),
              ),
            );
            await _reload();
          },
          child: Text('Sharing centre',
              style: elevateBody(
                  weight: FontWeight.w700, color: PesaColors.onCta)),
        ),
      ],
    );
  }
}

class _PartnerCard extends StatelessWidget {
  final Partnership partnership;
  final VoidCallback onTap;
  const _PartnerCard({required this.partnership, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = partnership;
    final pct = p.snapshot?.goalPct;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: ElevateSurface(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            if (pct != null)
              GoalRing(
                progress: (pct / 100).clamp(0.0, 1.0),
                size: 56,
                child: Text('${pct.round()}%',
                    style: elevateBody(size: 10, weight: FontWeight.w800)),
              )
            else
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: PesaColors.brand.withValues(alpha: 0.12),
                ),
                child: Icon(Icons.person_outline, color: PesaColors.brand),
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.peerName,
                      style: elevateBody(weight: FontWeight.w800, size: 15)),
                  const SizedBox(height: 4),
                  Text('${p.levelLabel} · ${p.statusLabel}',
                      style: elevateBody(
                          size: 12, color: PesaColors.textMuted)),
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

class _SentInviteCard extends StatelessWidget {
  final Partnership partnership;
  final VoidCallback onRevoke;
  final VoidCallback onOpen;

  const _SentInviteCard({
    required this.partnership,
    required this.onRevoke,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final p = partnership;
    final target = (p.inviteEmail != null && p.inviteEmail!.isNotEmpty)
        ? p.inviteEmail!
        : p.peerName;
    return ElevateSurface(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onOpen,
            borderRadius: BorderRadius.circular(12),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: PesaColors.brand.withValues(alpha: 0.12),
                ),
                child: Icon(Icons.mail_outline, color: PesaColors.brand),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(target,
                        style:
                            elevateBody(weight: FontWeight.w800, size: 14)),
                    const SizedBox(height: 4),
                    Text(
                      'Pending · ${p.levelLabel} · code ${p.inviteCode}',
                      style: elevateBody(
                          size: 12, color: PesaColors.textMuted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: PesaColors.textMuted),
            ]),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onRevoke,
              child: Text('Revoke',
                  style: elevateBody(
                      weight: FontWeight.w700, color: PesaColors.coral)),
            ),
          ),
        ],
      ),
    );
  }
}

String levelBlurb(int level) => switch (level) {
      0 => 'Goal name & %, streak and badges only.',
      1 => 'Plus whether weekly flexible spend is below / near / above usual.',
      2 => 'Plus rounded weekly totals per purpose (no payees).',
      _ => '',
    };

Future<Partnership?> showPartnerInviteSheet(
  BuildContext context, {
  required PartnersApi api,
}) async {
  final emailCtrl = TextEditingController();
  var level = 0;
  Partnership? created;
  var emailSent = false;
  String? emailError;
  var sending = false;

  await showModalBottomSheet<void>(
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
        if (created != null) {
          final mailed = created!.inviteEmail != null &&
              created!.inviteEmail!.isNotEmpty;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + pad),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Invite ready', style: elevateTitle(size: 18)),
                const SizedBox(height: 8),
                Text(
                  mailed
                      ? (emailSent
                          ? 'Email sent to ${created!.inviteEmail}. You can also share the code below.'
                          : 'Invite created, but the email did not send${emailError != null && emailError!.isNotEmpty ? ' ($emailError)' : ''}. Copy the link below and share it manually, or ask the server admin to check SMTP.')
                      : 'Share this code or link. It expires in 7 days.',
                  style: elevateBody(
                    size: 12,
                    color: mailed && !emailSent
                        ? PesaColors.coral
                        : PesaColors.textMuted,
                  ),
                ),
                const SizedBox(height: 14),
                SelectableText(created!.inviteCode,
                    style: elevateTitle(size: 28, color: PesaColors.brand)),
                const SizedBox(height: 10),
                SelectableText(created!.inviteLink,
                    style: elevateBody(size: 12, color: PesaColors.textMuted)),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(
                        ClipboardData(text: created!.inviteLink));
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(content: Text('Link copied')),
                      );
                    }
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: PesaColors.cta,
                    foregroundColor: PesaColors.onCta,
                  ),
                  icon: const Icon(Icons.copy),
                  label: Text('Copy link',
                      style: elevateBody(
                          weight: FontWeight.w800, color: PesaColors.onCta)),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text('Done',
                      style: elevateBody(color: PesaColors.textMuted)),
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + pad),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Invite a partner', style: elevateTitle(size: 18)),
                const SizedBox(height: 6),
                Text(
                  'We’ll email the invite code and link from ElevateApp. You can also share the code yourself.',
                  style: elevateBody(size: 12, color: PesaColors.textMuted),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Partner email',
                  ),
                ),
                const SizedBox(height: 14),
                Text('Sharing level',
                    style: elevateBody(size: 12, color: PesaColors.textMuted)),
                const SizedBox(height: 8),
                for (final lv in [0, 1, 2])
                  RadioListTile<int>(
                    contentPadding: EdgeInsets.zero,
                    value: lv,
                    groupValue: level,
                    activeColor: PesaColors.cta,
                    title: Text(
                      lv == 0
                          ? 'Level 0 · Progress'
                          : lv == 1
                              ? 'Level 1 · Weekly summary'
                              : 'Level 2 · Purpose totals',
                      style: elevateBody(weight: FontWeight.w700),
                    ),
                    subtitle: Text(levelBlurb(lv),
                        style: elevateBody(
                            size: 11, color: PesaColors.textMuted)),
                    onChanged: (v) => setLocal(() => level = v ?? 0),
                  ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: sending
                      ? null
                      : () async {
                          final email = emailCtrl.text.trim();
                          if (email.isEmpty) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text(
                                    'Enter their email to send the invite.'),
                              ),
                            );
                            return;
                          }
                          setLocal(() => sending = true);
                          try {
                            final result = await api.invite(
                              email: email,
                              level: level,
                            );
                            setLocal(() {
                              created = result.partnership;
                              emailSent = result.emailSent;
                              emailError = result.emailError;
                              sending = false;
                            });
                          } catch (e) {
                            setLocal(() => sending = false);
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(
                                  content: Text(e
                                      .toString()
                                      .replaceFirst('Exception: ', '')),
                                ),
                              );
                            }
                          }
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: PesaColors.cta,
                    foregroundColor: PesaColors.onCta,
                  ),
                  child: Text(sending ? 'Sending…' : 'Send invite',
                      style: elevateBody(
                          weight: FontWeight.w800, color: PesaColors.onCta)),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text('Cancel',
                      style: elevateBody(color: PesaColors.textMuted)),
                ),
              ],
            ),
          ),
        );
      });
    },
  );
  return created;
}

Future<bool?> showPartnerJoinSheet(
  BuildContext context, {
  required PartnersApi api,
}) async {
  final codeCtrl = TextEditingController();
  var level = 0;
  return showModalBottomSheet<bool>(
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
                Text('Join with invite code', style: elevateTitle(size: 18)),
                const SizedBox(height: 6),
                Text(
                  'Paste the code from your partner’s link. Confirm what you are willing to share.',
                  style: elevateBody(size: 12, color: PesaColors.textMuted),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: codeCtrl,
                  textCapitalization: TextCapitalization.none,
                  decoration: const InputDecoration(labelText: 'Invite code'),
                ),
                const SizedBox(height: 12),
                for (final lv in [0, 1, 2])
                  RadioListTile<int>(
                    contentPadding: EdgeInsets.zero,
                    value: lv,
                    groupValue: level,
                    activeColor: PesaColors.cta,
                    title: Text('Level $lv',
                        style: elevateBody(weight: FontWeight.w700)),
                    subtitle: Text(levelBlurb(lv),
                        style: elevateBody(
                            size: 11, color: PesaColors.textMuted)),
                    onChanged: (v) => setLocal(() => level = v ?? 0),
                  ),
                FilledButton(
                  onPressed: () async {
                    try {
                      await api.accept(
                        parsePartnerInviteInput(codeCtrl.text),
                        level: level,
                      );
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } catch (e) {
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(
                            content: Text(e
                                .toString()
                                .replaceFirst('Exception: ', '')),
                          ),
                        );
                      }
                    }
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: PesaColors.cta,
                    foregroundColor: PesaColors.onCta,
                  ),
                  child: Text('Accept',
                      style: elevateBody(
                          weight: FontWeight.w800, color: PesaColors.onCta)),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text('Not now',
                      style: elevateBody(color: PesaColors.textMuted)),
                ),
              ],
            ),
          ),
        );
      });
    },
  );
}

class PartnerDetailPage extends StatefulWidget {
  final Store store;
  final PartnersApi api;
  final String partnershipId;
  final List<Tx> txs;
  final List<Goal> goals;
  final Map<String, int> contributed;

  const PartnerDetailPage({
    super.key,
    required this.store,
    required this.api,
    required this.partnershipId,
    required this.txs,
    required this.goals,
    required this.contributed,
  });

  @override
  State<PartnerDetailPage> createState() => _PartnerDetailPageState();
}

class _PartnerDetailPageState extends State<PartnerDetailPage> {
  Partnership? _p;
  bool _busy = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await widget.api.list();
      final match = list.cast<Partnership?>().firstWhere(
            (e) => e?.id == widget.partnershipId,
            orElse: () => null,
          );
      if (!mounted) return;
      setState(() => _p = match);
    } catch (e) {
      if (!mounted) return;
      setState(() => _note = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _cheer() async {
    setState(() => _busy = true);
    try {
      await widget.api.cheer(widget.partnershipId);
      setState(() => _note = 'Cheer sent');
    } catch (e) {
      setState(() => _note = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _nudge() async {
    setState(() => _busy = true);
    try {
      await widget.api.nudge(widget.partnershipId);
      setState(() => _note = 'Gentle nudge sent (max one per day)');
    } catch (e) {
      setState(() => _note = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final snap = p?.snapshot;
    return Scaffold(
      backgroundColor: PesaColors.voidBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(p?.peerName ?? 'Partner', style: elevateTitle(size: 18)),
        actions: [
          if (p != null)
            IconButton(
              tooltip: 'Sharing',
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SharingCentrePage(
                      store: widget.store,
                      api: widget.api,
                    ),
                  ),
                );
                await _load();
              },
              icon: Icon(Icons.shield_outlined, color: PesaColors.brand),
            ),
        ],
      ),
      body: p == null
          ? Center(
              child: Text(_note ?? 'Loading…',
                  style: elevateBody(color: PesaColors.textMuted)))
          : MistBackground(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                children: [
                  ElevateSurface(
                    margin: EdgeInsets.zero,
                    padding: const EdgeInsets.all(20),
                    child: Column(children: [
                      GoalRing(
                        progress: ((snap?.goalPct ?? 0) / 100).clamp(0.0, 1.0),
                        size: 110,
                        child: Text(
                          snap?.goalPct == null
                              ? '—'
                              : '${snap!.goalPct!.round()}%',
                          style: elevateTitle(size: 20),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(snap?.goalName ?? 'No main goal shared yet',
                          style: elevateTitle(size: 16)),
                      const SizedBox(height: 6),
                      Text(
                        'Streak · ${snap?.streakWeeks ?? 0} wk · ${p.levelLabel}',
                        style: elevateBody(
                            size: 12, color: PesaColors.textMuted),
                      ),
                      if (snap?.weeklyBand != null && p.sharingLevel >= 1) ...[
                        const SizedBox(height: 10),
                        Text(
                          'This week: spending ${snap!.weeklyBand} usual',
                          style: elevateBody(
                              weight: FontWeight.w700,
                              color: PesaColors.brand),
                        ),
                      ],
                    ]),
                  ),
                  if (snap?.purposeTotals != null &&
                      p.sharingLevel >= 2 &&
                      snap!.purposeTotals!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text('Purpose totals (rounded)',
                        style: elevateTitle(size: 15)),
                    const SizedBox(height: 8),
                    for (final e in snap.purposeTotals!.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: ElevateSurface(
                          margin: EdgeInsets.zero,
                          padding: const EdgeInsets.all(12),
                          child: Row(children: [
                            Expanded(child: Text(e.key, style: elevateBody())),
                            Text(ksh(e.value),
                                style: elevateBody(weight: FontWeight.w800)),
                          ]),
                        ),
                      ),
                  ],
                  if (p.isPending) ...[
                    const SizedBox(height: 16),
                    Text('Invite code: ${p.inviteCode}',
                        style: elevateBody(weight: FontWeight.w700)),
                    SelectableText(p.inviteLink,
                        style: elevateBody(
                            size: 12, color: PesaColors.textMuted)),
                  ],
                  if (p.isActive) ...[
                    const SizedBox(height: 16),
                    Row(children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: _busy ? null : _cheer,
                          style: FilledButton.styleFrom(
                            backgroundColor: PesaColors.cta,
                            foregroundColor: PesaColors.onCta,
                          ),
                          child: Text('Cheer',
                              style: elevateBody(
                                  weight: FontWeight.w800,
                                  color: PesaColors.onCta)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _busy ? null : _nudge,
                          child: Text('Gentle nudge',
                              style: elevateBody(
                                  weight: FontWeight.w700,
                                  color: PesaColors.brand)),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                      'Nudges are fixed wording, max one per day. No spending details.',
                      style: elevateBody(
                          size: 11, color: PesaColors.textMuted),
                    ),
                  ],
                  if (_note != null) ...[
                    const SizedBox(height: 12),
                    Text(_note!,
                        style: elevateBody(
                            size: 13, color: PesaColors.emerald)),
                  ],
                ],
              ),
            ),
    );
  }
}

class SharingCentrePage extends StatefulWidget {
  final Store store;
  final PartnersApi api;
  const SharingCentrePage({super.key, required this.store, required this.api});

  @override
  State<SharingCentrePage> createState() => _SharingCentrePageState();
}

class _SharingCentrePageState extends State<SharingCentrePage> {
  List<Map<String, dynamic>> _partners = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final j = await widget.api.sharing();
      final raw = j['partners'] as List? ?? const [];
      if (!mounted) return;
      setState(() {
        _partners = [
          for (final e in raw) Map<String, dynamic>.from(e as Map),
        ];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _patch(String id, {int? level, String? status}) async {
    try {
      await widget.api.patch(id, sharingLevel: level, status: status);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _stopAll() async {
    for (final p in _partners) {
      final id = p['id'] as String?;
      final st = p['status'] as String?;
      if (id == null) continue;
      if (st == 'active' || st == 'paused' || st == 'pending') {
        await _patch(id, status: 'ended');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PesaColors.voidBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text('Sharing centre', style: elevateTitle(size: 18)),
      ),
      body: MistBackground(
        child: _loading
            ? ListView(
                padding: const EdgeInsets.fromLTRB(ElevateSpace.md, ElevateSpace.md, ElevateSpace.md, 40),
                children: const [
                  ElevateSkeleton(height: 80),
                  SizedBox(height: ElevateSpace.sm),
                  ElevateSkeleton(height: 120),
                ],
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(ElevateSpace.md, ElevateSpace.xs, ElevateSpace.md, 40),
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: ElevateSpace.sm),
                      child: ElevateErrorBanner(message: _error!, onRetry: _load),
                    ),
                  Text(
                    'Control what each partner can see. You can pause or stop anytime.',
                    style: elevateBody(size: 13, color: PesaColors.textMuted),
                  ),
                  const SizedBox(height: 14),
                  if (_partners.isEmpty)
                    Text('No active partnerships.',
                        style: elevateBody(color: PesaColors.textMuted))
                  else
                    for (final p in _partners) ...[
                      ElevateSurface(
                        margin: EdgeInsets.zero,
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p['peer_name']?.toString() ?? 'Partner',
                                style: elevateBody(weight: FontWeight.w800)),
                            Text(
                              '${p['status']} · level ${p['sharing_level']}',
                              style: elevateBody(
                                  size: 12, color: PesaColors.textMuted),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final lv in [0, 1, 2])
                                  ChoiceChip(
                                    label: Text('L$lv'),
                                    selected: p['sharing_level'] == lv,
                                    onSelected: (_) =>
                                        _patch(p['id'] as String, level: lv),
                                    selectedColor: PesaColors.chipSelected,
                                  ),
                                if (p['status'] == 'active')
                                  TextButton(
                                    onPressed: () => _patch(
                                        p['id'] as String,
                                        status: 'paused'),
                                    child: const Text('Pause'),
                                  ),
                                if (p['status'] == 'paused')
                                  TextButton(
                                    onPressed: () => _patch(
                                        p['id'] as String,
                                        status: 'active'),
                                    child: const Text('Resume'),
                                  ),
                                TextButton(
                                  onPressed: () => _patch(p['id'] as String,
                                      status: 'ended'),
                                  child: Text('Stop',
                                      style: elevateBody(
                                          color: PesaColors.coral)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  if (_partners.isNotEmpty)
                    FilledButton(
                      onPressed: _stopAll,
                      style: FilledButton.styleFrom(
                        backgroundColor: PesaColors.coral,
                        foregroundColor: PesaColors.onCta,
                      ),
                      child: const Text('Stop all sharing'),
                    ),
                  const SizedBox(height: 20),
                  Text('Never shared', style: elevateTitle(size: 15)),
                  const SizedBox(height: 8),
                  for (final line in neverSharedCopy)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(children: [
                        Icon(Icons.check_circle_outline,
                            size: 16, color: PesaColors.emerald),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(line,
                                style: elevateBody(size: 13))),
                      ]),
                    ),
                ],
              ),
      ),
    );
  }
}
