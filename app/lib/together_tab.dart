import 'package:flutter/material.dart';

import 'auth.dart';
import 'db.dart';
import 'models.dart';
import 'partners.dart';
import 'partners_ui.dart';
import 'rooms_ui.dart';
import 'theme.dart';

enum TogetherSegment { partners, rooms }

class TogetherTab extends StatefulWidget {
  final Store store;
  final List<Tx> txs;
  final List<Goal> goals;
  final Map<String, int> contributed;
  final VoidCallback? onOpenAccount;

  const TogetherTab({
    super.key,
    required this.store,
    required this.txs,
    required this.goals,
    required this.contributed,
    this.onOpenAccount,
  });

  @override
  State<TogetherTab> createState() => _TogetherTabState();
}

class _TogetherTabState extends State<TogetherTab> {
  TogetherSegment _seg = TogetherSegment.partners;

  @override
  Widget build(BuildContext context) {
    return MistBackground(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: PesaColors.surface,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(children: [
                _toggle('Partners', TogetherSegment.partners),
                _toggle('Rooms', TogetherSegment.rooms),
              ]),
            ),
          ),
          Expanded(
            child: _seg == TogetherSegment.partners
                ? PartnersPanel(
                    store: widget.store,
                    txs: widget.txs,
                    goals: widget.goals,
                    contributed: widget.contributed,
                    onSignedOutHint: widget.onOpenAccount,
                  )
                : RoomsPanel(
                    store: widget.store,
                    onSignedOutHint: widget.onOpenAccount,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _toggle(String label, TogetherSegment value) {
    final selected = _seg == value;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _seg = value),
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
      ),
    );
  }
}

/// Opens Sharing centre if signed in.
Future<void> openSharingCentre(BuildContext context, Store store) async {
  final session = await loadSession(store);
  if (session == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in to manage sharing.')),
      );
    }
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => SharingCentrePage(
        store: store,
        api: PartnersApi(store),
      ),
    ),
  );
}
