import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'common.dart';

class MemberTable extends StatelessWidget {
  const MemberTable({super.key});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final s = m.summary;
    return SectionCard(
      title: 'Spending by Member',
      child: Column(
        children: [
          for (final mb in m.breakdownMembers)
            _row(context, mb, s.spentByMem[mb] ?? 0, s.totalSpent,
                m.allowances[mb] ?? 0),
          const Divider(height: 18),
          Row(
            children: [
              Expanded(
                  child: Text('Total',
                      style: context.texts.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700))),
              Text(inr(s.totalSpent),
                  style: context.texts.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w800)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, String name, double spent, double total,
      double allowance) {
    final scheme = context.scheme;
    final share = total > 0 ? (spent / total) : 0.0;
    // With an allowance the bar shows how much of it is used (amber at 80%,
    // red at 100%); otherwise their share of the family's spending.
    final used = allowance > 0 ? spent / allowance : share;
    final barColor = allowance <= 0
        ? scheme.primary
        : used >= 1
            ? context.semantic.negative
            : used >= 0.8
                ? context.semantic.warning
                : context.semantic.positive;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    allowance > 0
                        ? '$name · ${inr(allowance)} allowance'
                        : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.texts.bodyMedium),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: used.clamp(0, 1),
                    minHeight: 5,
                    backgroundColor: scheme.surfaceContainerHighest,
                    color: barColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Text(inr(spent),
                textAlign: TextAlign.right, style: context.texts.bodyMedium),
          ),
          SizedBox(
            width: 44,
            child: Text('${(used * 100).round()}%',
                textAlign: TextAlign.right,
                style: context.texts.labelMedium
                    ?.copyWith(color: scheme.onSurfaceVariant)),
          ),
        ],
      ),
    );
  }
}
