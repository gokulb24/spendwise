import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'debts_screen.dart';
import 'events_screen.dart';
import 'family_dates_screen.dart';
import 'insurance_fund_screen.dart';
import 'investments_screen.dart';
import 'policies_screen.dart';
import 'recurring_screen.dart';
import 'settle_up_screen.dart';
import 'shopping_screen.dart';
import 'todo_screen.dart';

/// MoneyHub tab: the family's tools, grouped as Everyday, Family, and
/// Savings & protection.
class MoneyHubTab extends StatelessWidget {
  const MoneyHubTab({super.key});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;

    Widget heading(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Text(t,
              style: context.texts.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6)),
        );

    Widget tile({
      required IconData icon,
      required String title,
      required String subtitle,
      required Widget screen,
    }) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Card(
          color: scheme.surfaceContainerLow,
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: scheme.secondaryContainer,
              child: Icon(icon, color: scheme.onSecondaryContainer),
            ),
            title: Text(title),
            subtitle: Text(subtitle,
                style: context.texts.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) =>
                    ChangeNotifierProvider.value(value: m, child: screen))),
          ),
        ),
      );
    }

    final toBuy = m.shopping.where((i) => !i.done).length;
    final owe = m.suggestedPayments;
    final openEvents = m.events.where((e) => !e.closed).length;
    final nextDate = m.familyDates.isEmpty ? null : m.familyDates.first;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      children: [
        Text('MoneyHub',
            style: context.texts.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('Everything your family plans, shares and protects',
            style: context.texts.bodyMedium
                ?.copyWith(color: scheme.onSurfaceVariant)),
        heading('EVERYDAY'),
        tile(
          icon: Icons.checklist_rounded,
          title: 'To-do',
          subtitle: m.openTodos.isEmpty
              ? 'Plan your day, with alerts at the right time'
              : '${m.todayPlan.length} today'
                  '${m.overdueTodos.isNotEmpty ? ' · ${m.overdueTodos.length} overdue' : ''}'
                  ' · ${m.openTodos.length} open',
          screen: const TodoScreen(),
        ),
        tile(
          icon: Icons.shopping_cart_outlined,
          title: 'Shopping list',
          subtitle: toBuy == 0
              ? 'One shared list for the whole family'
              : '$toBuy to buy',
          screen: const ShoppingScreen(),
        ),
        tile(
          icon: Icons.cake_outlined,
          title: 'Important dates',
          subtitle: nextDate == null
              ? 'Birthdays & anniversaries · only you see these'
              : 'Next: ${nextDate.name} · only you see these',
          screen: const FamilyDatesScreen(),
        ),
        tile(
          icon: Icons.repeat,
          title: 'Recurring bills',
          subtitle: '${m.recurring.length} set up · added automatically, '
              'reminder the day before',
          screen: const RecurringScreen(),
        ),
        heading('FAMILY'),
        tile(
          icon: Icons.handshake_outlined,
          title: 'Settle up',
          subtitle: owe.isEmpty
              ? 'Split shared costs and see who owes whom'
              : '${owe.first.from} owes ${owe.first.to} ${inr(owe.first.amount)}'
                  '${owe.length > 1 ? ' · +${owe.length - 1} more' : ''}',
          screen: const SettleUpScreen(),
        ),
        tile(
          icon: Icons.celebration_outlined,
          title: 'Events',
          subtitle: m.events.isEmpty
              ? 'Budget a wedding, trip or festival'
              : '$openEvents ongoing · ${m.events.length} in all',
          screen: const EventsScreen(),
        ),
        heading('SAVINGS & PROTECTION'),
        tile(
          icon: Icons.account_balance_outlined,
          title: 'Debt tracker',
          subtitle: m.debts.isEmpty
              ? 'Track loans, EMIs and repayments'
              : '${m.debts.where((d) => !d.isFullyPaid).length} active · ${inr(m.totalOutstanding)} outstanding',
          screen: const DebtsScreen(),
        ),
        tile(
          icon: Icons.health_and_safety_outlined,
          title: 'Insurance fund',
          subtitle: m.payouts.isEmpty
              ? 'Track claims & settlements and where the money goes'
              : '${inr(m.fundAvailable)} available · ${m.payouts.length} payouts',
          screen: const InsuranceFundScreen(),
        ),
        tile(
          icon: Icons.shield_outlined,
          title: 'Insurance policies',
          subtitle: m.policies.isEmpty
              ? 'Premiums, cover and nominees, with reminders'
              : '${m.policies.length} '
                  '${m.policies.length == 1 ? 'policy' : 'policies'}'
                  ' · next due ${fmtDay(m.policies.first.nextDue)}',
          screen: const PoliciesScreen(),
        ),
        tile(
          icon: Icons.trending_up,
          title: 'Investments',
          subtitle: m.investments.isEmpty
              ? 'Track mutual funds, stocks, gold, FDs…'
              : '${m.investments.length} holdings · ${inr(m.totalPortfolioValue)}',
          screen: const InvestmentsScreen(),
        ),
      ],
    );
  }
}
