import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auth.dart';
import 'db.dart';
import 'goals.dart';
import 'insights.dart';
import 'rooms.dart';
import 'theme.dart';

class RoomsPanel extends StatefulWidget {
  final Store store;
  final VoidCallback? onSignedOutHint;

  const RoomsPanel({super.key, required this.store, this.onSignedOutHint});

  @override
  State<RoomsPanel> createState() => _RoomsPanelState();
}

class _RoomsPanelState extends State<RoomsPanel> {
  late final RoomsApi _api = RoomsApi(widget.store);
  List<Room> _mine = [];
  List<Room> _public = [];
  bool _loading = true;
  bool _signedIn = false;
  String? _error;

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
        _loading = false;
        _mine = [];
        _public = [];
      });
      return;
    }
    try {
      final mine = await _api.cachedOrMine();
      List<Room> pub = const [];
      try {
        pub = await _api.browsePublic();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _signedIn = true;
        _mine = mine;
        _public = pub.where((r) => !r.isMember).toList();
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

  Future<void> _openRoom(Room room) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RoomHomePage(store: widget.store, roomId: room.id),
      ),
    );
    await _reload();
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
              Icon(Icons.groups_2_outlined,
                  size: 44, color: PesaColors.brand.withValues(alpha: 0.7)),
              const SizedBox(height: 16),
              Text('Rooms', style: elevateTitle(size: 20)),
              const SizedBox(height: 8),
              Text(
                'Sign in to create or join savings rooms with chat and leaderboards.',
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
          Text('Rooms', style: elevateTitle(size: 17)),
          const Spacer(),
          TextButton(
            onPressed: () async {
              final ok = await showJoinRoomSheet(context, api: _api);
              if (ok == true) await _reload();
            },
            child: Text('Join',
                style: elevateBody(
                    weight: FontWeight.w700, color: PesaColors.brand)),
          ),
          TextButton.icon(
            onPressed: () async {
              final created = await showCreateRoomSheet(context, api: _api);
              if (created != null) {
                await widget.store.unlockBadge('room_starter');
                await _reload();
                if (mounted) await _openRoom(created);
              }
            },
            icon: Icon(Icons.add, size: 16, color: PesaColors.brand),
            label: Text('Create',
                style: elevateBody(
                    weight: FontWeight.w700, color: PesaColors.brand)),
          ),
        ]),
        Text(
          'Money stays in your group’s own till or account. Elevate only tracks progress.',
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
        if (_mine.isEmpty && _public.isEmpty)
          ElevateSurface(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
            child: Column(children: [
              Icon(Icons.savings_outlined,
                  size: 36,
                  color: PesaColors.textMuted.withValues(alpha: 0.5)),
              const SizedBox(height: 12),
              Text('No rooms yet', style: elevateTitle(size: 16)),
              const SizedBox(height: 6),
              Text(
                'Create a public or private room, invite friends, chat and climb the board.',
                textAlign: TextAlign.center,
                style: elevateBody(size: 13, color: PesaColors.textMuted),
              ),
            ]),
          ),
        if (_mine.isNotEmpty) ...[
          Text('My rooms', style: elevateTitle(size: 15)),
          const SizedBox(height: 8),
          for (final r in _mine) ...[
            _RoomCard(room: r, onTap: () => _openRoom(r)),
            const SizedBox(height: 10),
          ],
        ],
        if (_public.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Public rooms', style: elevateTitle(size: 15)),
          const SizedBox(height: 8),
          for (final r in _public) ...[
            _RoomCard(
              room: r,
              onTap: () async {
                try {
                  final joined = await _api.join(roomId: r.id);
                  await widget.store.unlockBadge('room_starter');
                  if (mounted) await _openRoom(joined);
                } catch (e) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                          e.toString().replaceFirst('Exception: ', '')),
                    ),
                  );
                }
              },
              actionLabel: 'Join',
            ),
            const SizedBox(height: 10),
          ],
        ],
      ],
    );
  }
}

class _RoomCard extends StatelessWidget {
  final Room room;
  final VoidCallback onTap;
  final String? actionLabel;
  const _RoomCard({required this.room, required this.onTap, this.actionLabel});

  @override
  Widget build(BuildContext context) {
    final r = room;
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
              progress: r.progress.clamp(0.0, 1.0),
              size: 56,
              child: Text('${(r.progress * 100).round()}%',
                  style: elevateBody(size: 10, weight: FontWeight.w800)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.name,
                      style: elevateBody(weight: FontWeight.w800, size: 15)),
                  const SizedBox(height: 4),
                  Text(
                    '${r.isPublic ? 'Public' : 'Private'} · ${r.memberCount} members · ${ksh(r.totalCents)} of ${ksh(r.targetCents)}',
                    style: elevateBody(size: 12, color: PesaColors.textMuted),
                  ),
                ],
              ),
            ),
            if (actionLabel != null)
              Text(actionLabel!,
                  style: elevateBody(
                      weight: FontWeight.w700, color: PesaColors.brand))
            else
              Icon(Icons.chevron_right_rounded, color: PesaColors.textMuted),
          ]),
        ),
      ),
    );
  }
}

Future<Room?> showCreateRoomSheet(
  BuildContext context, {
  required RoomsApi api,
}) async {
  final nameCtrl = TextEditingController();
  final targetCtrl = TextEditingController();
  final destCtrl = TextEditingController();
  final agreedCtrl = TextEditingController();
  var visibility = 'private';
  var creating = false;
  Room? created;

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
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + pad),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Create a room', style: elevateTitle(size: 18)),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Room name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: targetCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Target (Ksh)',
                    prefixText: 'Ksh ',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: destCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Destination (till / paybill / account)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: agreedCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Agreed weekly amount (optional)',
                    prefixText: 'Ksh ',
                  ),
                ),
                const SizedBox(height: 12),
                Text('Visibility',
                    style: elevateBody(size: 12, color: PesaColors.textMuted)),
                Row(children: [
                  ChoiceChip(
                    label: const Text('Private'),
                    selected: visibility == 'private',
                    onSelected: (_) => setLocal(() => visibility = 'private'),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Public'),
                    selected: visibility == 'public',
                    onSelected: (_) => setLocal(() => visibility = 'public'),
                  ),
                ]),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: creating
                      ? null
                      : () async {
                          final name = nameCtrl.text.trim();
                          final targetKsh =
                              int.tryParse(targetCtrl.text.trim()) ?? 0;
                          if (name.isEmpty || targetKsh <= 0) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                  content: Text('Name and target required.')),
                            );
                            return;
                          }
                          setLocal(() => creating = true);
                          try {
                            final agreed = int.tryParse(agreedCtrl.text.trim());
                            created = await api.create(
                              name: name,
                              targetCents: targetKsh * 100,
                              visibility: visibility,
                              destinationText: destCtrl.text.trim(),
                              agreedCents:
                                  agreed == null ? null : agreed * 100,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                          } catch (e) {
                            setLocal(() => creating = false);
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
                  child: Text(creating ? 'Creating…' : 'Create room',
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
  return created;
}

Future<bool?> showJoinRoomSheet(
  BuildContext context, {
  required RoomsApi api,
}) async {
  final codeCtrl = TextEditingController();
  return showModalBottomSheet<bool>(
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
            Text('Join with invite code', style: elevateTitle(size: 18)),
            const SizedBox(height: 12),
            TextField(
              controller: codeCtrl,
              decoration: const InputDecoration(labelText: 'Invite code or link'),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () async {
                try {
                  await api.join(code: parseRoomInviteInput(codeCtrl.text));
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(
                        content: Text(
                            e.toString().replaceFirst('Exception: ', '')),
                      ),
                    );
                  }
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: PesaColors.cta,
                foregroundColor: PesaColors.onCta,
              ),
              child: Text('Join room',
                  style: elevateBody(
                      weight: FontWeight.w800, color: PesaColors.onCta)),
            ),
          ],
        ),
      );
    },
  );
}

class RoomHomePage extends StatefulWidget {
  final Store store;
  final String roomId;
  const RoomHomePage({super.key, required this.store, required this.roomId});

  @override
  State<RoomHomePage> createState() => _RoomHomePageState();
}

class _RoomHomePageState extends State<RoomHomePage>
    with SingleTickerProviderStateMixin {
  late final RoomsApi _api = RoomsApi(widget.store);
  late final TabController _tabs =
      TabController(length: 3, vsync: this);
  Room? _room;
  List<RoomContribution> _contribs = [];
  bool _loading = true;
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() {
      if (_tabs.indexIsChanging) return;
      if (mounted) setState(() => _tabIndex = _tabs.index);
    });
    _reload();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final room = await _api.get(widget.roomId);
      final contribs = await _api.contributions(widget.roomId);
      if (!mounted) return;
      setState(() {
        _room = room;
        _contribs = contribs;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _addContribution() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Log contribution', style: elevateTitle(size: 18)),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Amount (Ksh)',
            prefixText: 'Ksh ',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Add',
                style: elevateBody(
                    weight: FontWeight.w800, color: PesaColors.brand)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final k = int.tryParse(ctrl.text.trim()) ?? 0;
    if (k <= 0) return;
    try {
      await _api.addContribution(widget.roomId, k * 100);
      await _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    return Scaffold(
      backgroundColor: PesaColors.voidBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(room?.name ?? 'Room', style: elevateTitle(size: 18)),
        actions: [
          if (room != null)
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => RoomSettingsPage(
                      store: widget.store,
                      room: room,
                    ),
                  ),
                );
                await _reload();
              },
            ),
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: PesaColors.brand,
          unselectedLabelColor: PesaColors.textMuted,
          tabs: const [
            Tab(text: 'Home'),
            Tab(text: 'Chat'),
            Tab(text: 'Board'),
          ],
        ),
      ),
      body: MistBackground(
        child: _loading || room == null
            ? ListView(
                padding: const EdgeInsets.all(ElevateSpace.md),
                children: const [
                  ElevateSkeleton(height: 100),
                  SizedBox(height: ElevateSpace.sm),
                  ElevateSkeleton(height: 160),
                  SizedBox(height: ElevateSpace.sm),
                  ElevateSkeleton(height: 72),
                ],
              )
            : TabBarView(
                controller: _tabs,
                children: [
                  _homeTab(room),
                  RoomChatPane(store: widget.store, room: room),
                  RoomLeaderboardPane(api: _api, roomId: room.id),
                ],
              ),
      ),
      floatingActionButton: _tabIndex == 0
          ? FloatingActionButton.extended(
              onPressed: _addContribution,
              backgroundColor: PesaColors.cta,
              foregroundColor: PesaColors.onCta,
              label: const Text('Log save'),
              icon: const Icon(Icons.add),
            )
          : null,
    );
  }

  Widget _homeTab(Room room) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      children: [
        ElevateSurface(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            GoalRing(
              progress: room.progress.clamp(0.0, 1.0),
              size: 110,
              child: Text('${(room.progress * 100).round()}%',
                  style: elevateTitle(size: 18)),
            ),
            const SizedBox(height: 12),
            Text('${ksh(room.totalCents)} of ${ksh(room.targetCents)}',
                style: elevateTitle(size: 16)),
            const SizedBox(height: 4),
            Text(
              '${room.memberCount} members · ${room.isPublic ? 'Public' : 'Private'}',
              style: elevateBody(size: 12, color: PesaColors.textMuted),
            ),
            if (room.destinationText.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Destination · ${room.destinationText}',
                  style: elevateBody(size: 12, color: PesaColors.textMuted)),
            ],
            const SizedBox(height: 10),
            SelectableText('Code ${room.inviteCode}',
                style: elevateBody(weight: FontWeight.w700)),
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: room.inviteLink));
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Invite link copied')),
                  );
                }
              },
              child: Text('Copy invite link',
                  style: elevateBody(
                      weight: FontWeight.w700, color: PesaColors.brand)),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Text('Contributions', style: elevateTitle(size: 15)),
        const SizedBox(height: 8),
        if (_contribs.isEmpty)
          Text('No contributions yet.',
              style: elevateBody(size: 13, color: PesaColors.textMuted))
        else
          for (final c in _contribs) ...[
            ElevateSurface(
              margin: EdgeInsets.zero,
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.displayName,
                          style: elevateBody(weight: FontWeight.w700)),
                      Text(
                        c.amountCents == null
                            ? 'Hidden amount · ${c.status}'
                            : '${ksh(c.amountCents!)} · ${c.status}',
                        style: elevateBody(
                            size: 12, color: PesaColors.textMuted),
                      ),
                    ],
                  ),
                ),
                if (room.canModerate && c.status == 'self_reported')
                  TextButton(
                    onPressed: () async {
                      await _api.confirmContribution(room.id, c.id);
                      await _reload();
                    },
                    child: Text('Confirm',
                        style: elevateBody(
                            weight: FontWeight.w700, color: PesaColors.brand)),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}

class RoomChatPane extends StatefulWidget {
  final Store store;
  final Room room;
  const RoomChatPane({super.key, required this.store, required this.room});

  @override
  State<RoomChatPane> createState() => _RoomChatPaneState();
}

class _RoomChatPaneState extends State<RoomChatPane> {
  late final RoomsApi _api = RoomsApi(widget.store);
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  List<RoomMessage> _msgs = [];
  Timer? _poll;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    try {
      final since = _msgs.isEmpty ? null : _msgs.last.createdAt;
      final fresh = await _api.messages(widget.room.id, since: since);
      if (fresh.isEmpty) {
        if (_msgs.isEmpty) {
          final all = await _api.messages(widget.room.id);
          if (!mounted) return;
          setState(() => _msgs = all);
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        if (since == null) {
          _msgs = fresh;
        } else {
          final ids = _msgs.map((m) => m.id).toSet();
          _msgs = [..._msgs, ...fresh.where((m) => !ids.contains(m.id))];
        }
      });
      await widget.store.upsertRoomMessageCache([
        for (final m in _msgs)
          {
            'id': m.id,
            'room_id': widget.room.id,
            'user_id': m.userId,
            'display_name': m.displayName,
            'body': m.body,
            'created_at': m.createdAt,
            'is_me': m.isMe ? 1 : 0,
          },
      ]);
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent + 80,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    } catch (_) {
      if (!quiet || !mounted) return;
    }
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final m = await _api.sendMessage(widget.room.id, text);
      _ctrl.clear();
      setState(() {
        _msgs = [..._msgs, m];
        _sending = false;
      });
    } catch (e) {
      setState(() => _sending = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            itemCount: _msgs.length,
            itemBuilder: (ctx, i) {
              final m = _msgs[i];
              final mine = m.isMe;
              return Align(
                alignment:
                    mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * 0.78,
                  ),
                  decoration: BoxDecoration(
                    color: mine
                        ? PesaColors.brand.withValues(alpha: 0.18)
                        : PesaColors.surface,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!mine)
                        Text(m.displayName,
                            style: elevateBody(
                                size: 11,
                                weight: FontWeight.w700,
                                color: PesaColors.brand)),
                      Text(m.body, style: elevateBody(size: 14)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  decoration: const InputDecoration(
                    hintText: 'Message the room…',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _sending ? null : _send,
                style: IconButton.styleFrom(
                  backgroundColor: PesaColors.cta,
                  foregroundColor: PesaColors.onCta,
                ),
                icon: const Icon(Icons.send_rounded),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

class RoomLeaderboardPane extends StatefulWidget {
  final RoomsApi api;
  final String roomId;
  const RoomLeaderboardPane({super.key, required this.api, required this.roomId});

  @override
  State<RoomLeaderboardPane> createState() => _RoomLeaderboardPaneState();
}

class _RoomLeaderboardPaneState extends State<RoomLeaderboardPane> {
  String _board = 'consistency';
  List<LeaderboardEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final entries =
          await widget.api.leaderboard(widget.roomId, board: _board);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Row(children: [
            for (final b in ['consistency', 'progress', 'improved']) ...[
              Expanded(
                child: ChoiceChip(
                  label: Text(
                    b == 'consistency'
                        ? 'Consistency'
                        : b == 'progress'
                            ? 'Progress'
                            : 'Improved',
                    style: elevateBody(size: 11, weight: FontWeight.w700),
                  ),
                  selected: _board == b,
                  onSelected: (_) {
                    setState(() => _board = b);
                    _load();
                  },
                ),
              ),
              if (b != 'improved') const SizedBox(width: 6),
            ],
          ]),
        ),
        Expanded(
          child: _loading
              ? ListView(
                  padding: const EdgeInsets.all(ElevateSpace.md),
                  children: const [
                    ElevateSkeleton(height: 64),
                    SizedBox(height: ElevateSpace.xs),
                    ElevateSkeleton(height: 64),
                    SizedBox(height: ElevateSpace.xs),
                    ElevateSkeleton(height: 64),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(ElevateSpace.md, ElevateSpace.md, ElevateSpace.md, 100),
                  children: [
                    if (_entries.isEmpty)
                      ElevateEmptyState(
                        icon: Icons.emoji_events_outlined,
                        title: 'No rankings yet',
                        body: 'Log a contribution to climb the board.',
                      )
                    else ...[
                      for (var i = 0; i < _entries.length; i++)
                        _AnimatedRankRow(
                          entry: _entries[i],
                          delayMs: i * 60,
                          podium: _entries[i].rank <= 3,
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _AnimatedRankRow extends StatefulWidget {
  final LeaderboardEntry entry;
  final int delayMs;
  final bool podium;
  const _AnimatedRankRow({
    required this.entry,
    required this.delayMs,
    required this.podium,
  });

  @override
  State<_AnimatedRankRow> createState() => _AnimatedRankRowState();
}

class _AnimatedRankRowState extends State<_AnimatedRankRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: ElevateMotion.page,
  );
  late final Animation<double> _fade =
      CurvedAnimation(parent: _c, curve: Curves.easeOut);
  late final Animation<Offset> _slide = Tween(
    begin: const Offset(0, 0.12),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _c, curve: ElevateMotion.emphasized));
  bool _started = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (ElevateMotion.reduce(context)) {
      _c.value = 1;
      return;
    }
    Future.delayed(Duration(milliseconds: widget.delayMs.clamp(0, 180)), () {
      if (mounted) _c.forward();
    });
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: Padding(
          padding: const EdgeInsets.only(bottom: ElevateSpace.xs),
          child: ElevateSurface(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.podium
                      ? PesaColors.brand.withValues(alpha: 0.2)
                      : PesaColors.surface,
                ),
                child: Text('#${e.rank}',
                    style: elevateBody(weight: FontWeight.w800)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.isMe ? '${e.displayName} (you)' : e.displayName,
                      style: elevateBody(weight: FontWeight.w800),
                    ),
                    if (e.title != null) ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: PesaColors.cta.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(e.title!,
                            style: elevateBody(
                                size: 11,
                                weight: FontWeight.w800,
                                color: PesaColors.brand)),
                      ),
                    ],
                  ],
                ),
              ),
              Text('${e.score}',
                  style: elevateTitle(size: 18, color: PesaColors.brand)),
            ]),
          ),
        ),
      ),
    );
  }
}

class RoomSettingsPage extends StatefulWidget {
  final Store store;
  final Room room;
  const RoomSettingsPage({super.key, required this.store, required this.room});

  @override
  State<RoomSettingsPage> createState() => _RoomSettingsPageState();
}

class _RoomSettingsPageState extends State<RoomSettingsPage> {
  late final RoomsApi _api = RoomsApi(widget.store);
  late bool _showAmounts = widget.room.showAmounts;
  late bool _inRankings = widget.room.appearInRankings;

  Future<void> _saveFlags() async {
    await _api.patch(
      widget.room.id,
      showAmounts: _showAmounts,
      appearInRankings: _inRankings,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PesaColors.voidBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text('Room settings', style: elevateTitle(size: 18)),
      ),
      body: MistBackground(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SwitchListTile(
              title: Text('Show my amounts',
                  style: elevateBody(weight: FontWeight.w700)),
              value: _showAmounts,
              onChanged: (v) async {
                setState(() => _showAmounts = v);
                await _saveFlags();
              },
            ),
            SwitchListTile(
              title: Text('Appear in rankings',
                  style: elevateBody(weight: FontWeight.w700)),
              subtitle: Text('Off = shown as Hidden member',
                  style: elevateBody(size: 12, color: PesaColors.textMuted)),
              value: _inRankings,
              onChanged: (v) async {
                setState(() => _inRankings = v);
                await _saveFlags();
              },
            ),
            const SizedBox(height: 20),
            if (!widget.room.isOwner)
              FilledButton(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text('Leave room?', style: elevateTitle(size: 18)),
                      content: Text(
                        'Past contributions stay in the team total. Your own transactions are unaffected.',
                        style: elevateBody(size: 13),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Stay'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text('Leave',
                              style: elevateBody(
                                  weight: FontWeight.w800,
                                  color: PesaColors.coral)),
                        ),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  await _api.leave(widget.room.id);
                  if (!mounted) return;
                  Navigator.of(context).pop();
                  Navigator.of(context).pop();
                },
                style: FilledButton.styleFrom(
                  backgroundColor: PesaColors.coral,
                  foregroundColor: PesaColors.onCta,
                ),
                child: const Text('Leave room'),
              ),
            if (widget.room.isOwner)
              FilledButton(
                onPressed: () async {
                  await _api.patch(widget.room.id, status: 'closed');
                  if (!mounted) return;
                  Navigator.of(context).pop();
                  Navigator.of(context).pop();
                },
                style: FilledButton.styleFrom(
                  backgroundColor: PesaColors.coral,
                  foregroundColor: PesaColors.onCta,
                ),
                child: const Text('Close room'),
              ),
          ],
        ),
      ),
    );
  }
}
