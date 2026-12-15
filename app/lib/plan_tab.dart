import 'package:flutter/material.dart';

import 'theme.dart';

enum PlanSegment { budgets, purposes, goals }

class PlanTab extends StatelessWidget {
  final PlanSegment segment;
  final ValueChanged<PlanSegment> onSegment;
  final Widget budgets;
  final Widget purposes;
  final Widget goals;

  const PlanTab({
    super.key,
    required this.segment,
    required this.onSegment,
    required this.budgets,
    required this.purposes,
    required this.goals,
  });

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
                _seg('Budgets', PlanSegment.budgets),
                _seg('Purposes', PlanSegment.purposes),
                _seg('Goals', PlanSegment.goals),
              ]),
            ),
          ),
          Expanded(
            child: switch (segment) {
              PlanSegment.budgets => budgets,
              PlanSegment.purposes => purposes,
              PlanSegment.goals => goals,
            },
          ),
        ],
      ),
    );
  }

  Widget _seg(String label, PlanSegment value) {
    final selected = segment == value;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => onSegment(value),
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
              size: 12,
              color: selected ? PesaColors.onChipSelected : PesaColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}
