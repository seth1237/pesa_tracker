import 'package:flutter/material.dart';

import 'theme.dart';

enum TogetherSegment { partners, rooms }

class TogetherTab extends StatefulWidget {
  const TogetherTab({super.key});

  @override
  State<TogetherTab> createState() => _TogetherTabState();
}

class _TogetherTabState extends State<TogetherTab> {
  TogetherSegment _seg = TogetherSegment.partners;

  @override
  Widget build(BuildContext context) {
    return MistBackground(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
        children: [
          Container(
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
          const SizedBox(height: 28),
          GlassPanel(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
            child: Column(
              children: [
                Icon(
                  _seg == TogetherSegment.partners
                      ? Icons.people_outline_rounded
                      : Icons.groups_2_outlined,
                  size: 44,
                  color: PesaColors.brand.withValues(alpha: 0.7),
                ),
                const SizedBox(height: 16),
                Text(
                  _seg == TogetherSegment.partners
                      ? 'Partners'
                      : 'Rooms',
                  style: elevateTitle(size: 20),
                ),
                const SizedBox(height: 8),
                Text(
                  _seg == TogetherSegment.partners
                      ? 'Share goals and cheer each other on. Partner invites arrive in a later update.'
                      : 'Join savings rooms and friendly leaderboards. Coming soon.',
                  textAlign: TextAlign.center,
                  style: elevateBody(size: 13, color: PesaColors.textMuted),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          _seg == TogetherSegment.partners
                              ? 'Partners coming soon'
                              : 'Rooms coming soon',
                        ),
                      ),
                    );
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: PesaColors.cta,
                    foregroundColor: PesaColors.onCta,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    _seg == TogetherSegment.partners
                        ? 'Invite a partner'
                        : 'Browse rooms',
                    style: elevateBody(
                        weight: FontWeight.w800, color: PesaColors.onCta),
                  ),
                ),
              ],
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
