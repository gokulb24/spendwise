import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../utils/pdf_report.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/dashboard_summaries.dart';
import '../widgets/expense_log.dart';
import '../widgets/kpi_cards.dart';
import '../widgets/member_table.dart';
import '../widgets/month_picker.dart';
import 'ai_assistant_screen.dart';
import 'debts_screen.dart';

class DashboardTab extends StatelessWidget {
  final VoidCallback? onSeeAllExpenses;
  const DashboardTab({super.key, this.onSeeAllExpenses});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    return RefreshIndicator(
      onRefresh: () async => Future.delayed(const Duration(milliseconds: 400)),
      child: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 720;
        return CustomScrollView(
          slivers: [
            SliverPadding(
              // Float the gradient header like the other cards.
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              sliver: SliverToBoxAdapter(child: _Header(m: m)),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
              sliver: SliverList.list(children: [
                const _HealthScoreCard(),
                const SizedBox(height: 16),
                const _AiCard(),
                const SizedBox(height: 16),
                const KpiCards(),
                if (m.debts.any((d) => !d.isFullyPaid)) ...[
                  const SizedBox(height: 16),
                  const _DebtSummaryCard(),
                ],
                const SizedBox(height: 16),
                // Compact, read-only summaries; editing lives in the
                // "Income & budgets" screen opened from their Edit buttons.
                _pair(wide, const IncomeSummaryCard(), const BudgetSummaryCard()),
                const SizedBox(height: 16),
                if (m.summary.totalSpent > 0)
                  _pair(wide, const CategoryChartCard(), const MemberTable())
                else
                  const NoSpendingCard(),
                const SizedBox(height: 16),
                ExpenseLog(onSeeAll: onSeeAllExpenses),
                const SizedBox(height: 16),
                const _MonthlyPdfCard(),
              ]),
            ),
          ],
        );
      }),
    );
  }

  Widget _pair(bool wide, Widget a, Widget b) {
    if (!wide) {
      return Column(children: [a, const SizedBox(height: 16), b]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: a),
        const SizedBox(width: 14),
        Expanded(child: b),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  final AppModel m;
  const _Header({required this.m});

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    final name = (m.user?.displayName?.trim().isNotEmpty ?? false)
        ? m.user!.displayName!.split(' ').first
        : 'there';
    final pretty = name.isEmpty
        ? name
        : name[0].toUpperCase() + name.substring(1).toLowerCase();
    // Minimal: plain text on the page, generous space, no coloured block.
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Hello, $pretty',
              style: context.texts.headlineMedium
                  ?.copyWith(color: scheme.onSurface)),
          const SizedBox(height: 2),
          Text(m.family?.name ?? 'Your family',
              style: context.texts.bodyLarge
                  ?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          const _MonthSelector(),
        ],
      ),
    );
  }
}

/// Download / share the monthly PDF (summary, budgets vs actual, spending by
/// member and the full expense log) for the month picked above.
class _MonthlyPdfCard extends StatelessWidget {
  const _MonthlyPdfCard();

  Future<void> _download(BuildContext context) async {
    final m = context.read<AppModel>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      await shareMonthlyReport(
        month: m.currentMonth,
        members: m.members,
        monthExpenses: m.monthExpenses,
        budgets: m.currentBudgets,
        summary: m.summary,
      );
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('Could not create the PDF. $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    return Card(
      child: InkWell(
        onTap: () => _download(context),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(14)),
                child: Icon(Icons.picture_as_pdf_outlined,
                    color: scheme.primary, size: 22),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Monthly report', style: context.texts.titleMedium),
                    const SizedBox(height: 2),
                    Text('Download a PDF for ${monthLabel(m.currentMonth)}',
                        style: context.texts.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              Icon(Icons.download_outlined, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _AiCard extends StatelessWidget {
  const _AiCard();
  @override
  Widget build(BuildContext context) {
    final m = context.read<AppModel>();
    final scheme = context.scheme;
    return Card(
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => ChangeNotifierProvider.value(
                value: m, child: const AiAssistantScreen()))),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(14)),
                child: Icon(Icons.auto_awesome, color: scheme.primary, size: 22),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('AI Assistant', style: context.texts.titleMedium),
                    const SizedBox(height: 2),
                    Text('Summarise this month or ask about your money',
                        style: context.texts.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _DebtSummaryCard extends StatelessWidget {
  const _DebtSummaryCard();
  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    final active = m.debts.where((d) => !d.isFullyPaid).length;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => ChangeNotifierProvider.value(
                value: m, child: const DebtsScreen()))),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(12)),
                child: Icon(Icons.account_balance_outlined,
                    color: scheme.onSecondaryContainer),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Debt outstanding',
                        style: context.texts.labelMedium
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                    Text(inr(m.totalOutstanding),
                        style: context.texts.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
              Text('$active active',
                  style: context.texts.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant)),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

class _MonthSelector extends StatelessWidget {
  const _MonthSelector();
  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          final picked = await showMonthPicker(context, m.currentMonth);
          if (picked != null) m.setMonth(picked);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.calendar_month_outlined,
                  size: 20, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(monthLabel(m.currentMonth),
                    style: context.texts.titleMedium
                        ?.copyWith(color: scheme.onSurface)),
              ),
              Icon(Icons.expand_more, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// A simple, transparent "financial health" gauge derived from the current
/// month's savings rate and budget adherence. (Heuristic, not advice.)
class _HealthScoreCard extends StatelessWidget {
  const _HealthScoreCard();

  int _score(AppModel m) {
    final s = m.summary;
    var score = 50.0;
    if (s.income > 0) {
      final savingsRate = s.netSavings / s.income; // -inf..1
      score += savingsRate.clamp(-1, 1) * 35;
    }
    if (s.totalBudget > 0) {
      final overshoot = (s.totalSpent - s.totalBudget) / s.totalBudget;
      score -= overshoot.clamp(0, 1) * 25;
    }
    return score.clamp(0, 100).round();
  }

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    final sem = context.semantic;
    final score = _score(m);
    final color = score >= 70
        ? sem.positive
        : score >= 40
            ? sem.warning
            : sem.negative;
    final label = score >= 70
        ? 'Healthy'
        : score >= 40
            ? 'Watch spending'
            : 'Over budget';
    return SectionCard(
      title: 'Financial Health',
      child: Row(
        children: [
          SizedBox(
            width: 76,
            height: 76,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 76,
                  height: 76,
                  child: CircularProgressIndicator(
                    value: score / 100,
                    strokeWidth: 8,
                    backgroundColor: scheme.surfaceContainerHighest,
                    color: color,
                  ),
                ),
                Text('$score',
                    style: context.texts.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: context.texts.titleMedium
                        ?.copyWith(color: color, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                    'Based on this month\'s savings rate and how close you are '
                    'to your total budget.',
                    style: context.texts.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
