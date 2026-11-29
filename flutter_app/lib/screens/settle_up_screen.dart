import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_model.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// Settle up: who owes whom from expenses marked "Split with family", and the
/// fewest payments that square everyone up.
class SettleUpScreen extends StatelessWidget {
  const SettleUpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppModel>();
    final scheme = context.scheme;
    final balances = m.balances.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final pay = m.suggestedPayments;
    final splitCount = m.expenses.where((e) => e.isSplit).length;
    return Scaffold(
      appBar: AppBar(title: const Text('Settle up')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (splitCount == 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(children: [
                Icon(Icons.handshake_outlined, size: 48, color: scheme.primary),
                const SizedBox(height: 12),
                Text('Share costs fairly',
                    style: context.texts.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(
                    'When one person pays for something the family shares, '
                    'turn on "Split with family" in the expense. This screen '
                    'then shows who owes whom.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.onSurfaceVariant)),
              ]),
            )
          else ...[
            SectionCard(
              title: pay.isEmpty ? 'All settled up 🎉' : 'Suggested payments',
              subtitle: pay.isEmpty
                  ? 'Nobody owes anybody'
                  : 'The fewest payments to square everyone up',
              child: Column(
                children: [
                  for (final p in pay)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        Expanded(
                          child: Text.rich(TextSpan(children: [
                            TextSpan(
                                text: p.from,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            const TextSpan(text: ' pays '),
                            TextSpan(
                                text: p.to,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                          ])),
                        ),
                        Text(inr(p.amount),
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(width: 8),
                        if (m.canEdit)
                          TextButton(
                            onPressed: () async {
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  title: const Text('Mark as paid?'),
                                  content: Text(
                                      '${p.from} paid ${p.to} ${inr(p.amount)}.'),
                                  actions: [
                                    TextButton(
                                        onPressed: () => Navigator.pop(c, false),
                                        child: const Text('Cancel')),
                                    FilledButton(
                                        onPressed: () => Navigator.pop(c, true),
                                        child: const Text('Mark paid')),
                                  ],
                                ),
                              );
                              if (ok == true) {
                                await m.addSettlement(p.from, p.to, p.amount);
                              }
                            },
                            child: const Text('Paid'),
                          ),
                      ]),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (balances.isNotEmpty)
              SectionCard(
                title: 'Balances',
                subtitle: 'From $splitCount shared '
                    '${splitCount == 1 ? 'expense' : 'expenses'}',
                child: Column(children: [
                  for (final b in balances)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        Expanded(child: Text(b.key)),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                              b.value >= 0
                                  ? 'gets back ${inr(b.value)}'
                                  : 'owes ${inr(-b.value)}',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: b.value >= 0
                                      ? context.semantic.positive
                                      : context.semantic.negative)),
                        ),
                      ]),
                    ),
                ]),
              ),
          ],
          if (m.settlements.isNotEmpty) ...[
            const SizedBox(height: 12),
            SectionCard(
              title: 'Payments made',
              child: Column(children: [
                for (final s in m.settlements)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${s.from} paid ${s.to}'),
                    subtitle: Text(fmtDay(s.date)),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(inr(s.amount),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (m.canEdit)
                        IconButton(
                          tooltip: 'Undo this payment',
                          icon: const Icon(Icons.undo, size: 20),
                          onPressed: () => m.deleteSettlement(s.id),
                        ),
                    ]),
                  ),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}
