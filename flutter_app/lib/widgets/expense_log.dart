import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'common.dart';
import 'expense_tile.dart';

/// Family activity on the Dashboard: the latest expenses anyone in the family
/// added, with who added them and when ("Amma added · 2h ago").
class ExpenseLog extends StatelessWidget {
  final int limit;
  final VoidCallback? onSeeAll;
  const ExpenseLog({super.key, this.limit = 5, this.onSeeAll});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final shown = m.recentActivity(limit);
    return SectionCard(
      title: 'Family activity',
      subtitle: 'Latest added for ${monthLabel(m.currentMonth)}',
      trailing: (onSeeAll != null && m.monthExpenses.length > limit)
          ? TextButton(onPressed: onSeeAll, child: const Text('See all'))
          : null,
      child: shown.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text('No expenses for ${monthLabel(m.currentMonth)} yet.',
                    style: TextStyle(color: context.scheme.onSurfaceVariant)),
              ),
            )
          : Column(
              children: [
                for (final e in shown)
                  ExpenseListItem(e: e, dense: true, activity: true),
              ],
            ),
    );
  }
}
