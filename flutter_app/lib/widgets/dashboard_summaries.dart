import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../screens/budget_editor_screen.dart';
import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'common.dart';
import 'expense_tile.dart' show showEditExpense;

/// Opens the full-screen editor for this month's income and budgets.
void openBudgetEditor(BuildContext context) {
  final m = context.read<AppModel>();
  Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChangeNotifierProvider.value(
          value: m, child: const BudgetEditorScreen())));
}

// Hidden for view-only members.
Widget? _editButton(BuildContext context) =>
    context.read<AppModel>().canEdit
        ? TextButton.icon(
            onPressed: () => openBudgetEditor(context),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edit'),
          )
        : null;

/// Read-only income for the month: the total, plus who earned it.
class IncomeSummaryCard extends StatelessWidget {
  const IncomeSummaryCard({super.key});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    final income = m.currentIncome;
    final earners = [
      for (final mb in m.members)
        if ((income[mb] ?? 0) > 0) (mb, income[mb]!),
    ]..sort((a, b) => b.$2.compareTo(a.$2));

    return SectionCard(
      title: 'Income',
      subtitle: monthLabel(m.currentMonth),
      trailing: _editButton(context),
      child: earners.isEmpty
          ? Text('No income entered for this month yet. Tap Edit to add it.',
              style: TextStyle(color: scheme.onSurfaceVariant))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(inr(m.summary.income),
                    style: context.texts.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (name, amt) in earners)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: scheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text('${name.split(' ').first} · ${inr(amt)}',
                            style: context.texts.labelLarge?.copyWith(
                                color: scheme.onSecondaryContainer)),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// Read-only budget progress: the categories most at risk first, with a
/// link to the full editor.
class BudgetSummaryCard extends StatelessWidget {
  const BudgetSummaryCard({super.key});

  static const _shown = 5;

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    final s = m.summary;
    final budgets = m.currentBudgets;
    final rows = [
      for (final c in {...m.categories, ...s.spentByCat.keys})
        if ((budgets[c] ?? 0) > 0 || (s.spentByCat[c] ?? 0) > 0)
          (c, (s.spentByCat[c] ?? 0).toDouble(), (budgets[c] ?? 0).toDouble()),
    ]..sort((a, b) {
        double ratio((String, double, double) r) =>
            r.$3 > 0 ? r.$2 / r.$3 : (r.$2 > 0 ? 9 : 0);
        final byRatio = ratio(b).compareTo(ratio(a));
        return byRatio != 0 ? byRatio : b.$3.compareTo(a.$3);
      });

    return SectionCard(
      title: 'Budgets',
      subtitle: s.totalBudget > 0
          ? '${inr(s.totalSpent)} of ${inr(s.totalBudget)} used'
          : monthLabel(m.currentMonth),
      trailing: _editButton(context),
      child: rows.isEmpty
          ? Text('No budgets set for this month yet. Tap Edit to set them.',
              style: TextStyle(color: scheme.onSurfaceVariant))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // View-only members can't open the editor, so show them all.
                for (final r in rows.take(m.canEdit ? _shown : rows.length))
                  _BudgetBar(r.$1, r.$2, r.$3),
                if (m.canEdit && rows.length > _shown)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => openBudgetEditor(context),
                      child: Text('See all ${rows.length} budgets'),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _BudgetBar extends StatelessWidget {
  final String category;
  final double spent;
  final double budget;
  const _BudgetBar(this.category, this.spent, this.budget);

  @override
  Widget build(BuildContext context) {
    final sem = context.semantic;
    final scheme = context.scheme;
    final pct = budget > 0 ? spent / budget : (spent > 0 ? 1.0 : 0.0);
    final color = pct >= 1
        ? sem.negative
        : pct >= 0.8
            ? sem.warning
            : sem.positive;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
                child: Text(category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.texts.bodyMedium)),
            const SizedBox(width: 8),
            // Flexible so very large system text wraps instead of overflowing.
            Flexible(
              child: Text(
                  budget > 0
                      ? '${inr(spent)} / ${inr(budget)}'
                      : '${inr(spent)} · no budget',
                  textAlign: TextAlign.right,
                  style: context.texts.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant)),
            ),
          ]),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: pct.clamp(0, 1).toDouble(),
              minHeight: 6,
              backgroundColor: scheme.surfaceContainerHighest,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown instead of empty charts when nothing has been spent this month.
class NoSpendingCard extends StatelessWidget {
  const NoSpendingCard({super.key});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    return SectionCard(
      title: 'Spending',
      subtitle: monthLabel(m.currentMonth),
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(12)),
          child: Icon(Icons.receipt_long_outlined,
              color: scheme.onSecondaryContainer),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text('No expenses recorded yet. Charts appear once you add one.',
              style: TextStyle(color: scheme.onSurfaceVariant)),
        ),
        const SizedBox(width: 8),
        FilledButton.tonal(
          onPressed: () => showEditExpense(context, m, null),
          child: const Text('Add'),
        ),
      ]),
    );
  }
}
