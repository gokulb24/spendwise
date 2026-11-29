import 'package:flutter_test/flutter_test.dart';

import 'package:family_expense_tracker/models/debt.dart';
import 'package:family_expense_tracker/models/expense.dart';
import 'package:family_expense_tracker/models/family_extras.dart';
import 'package:family_expense_tracker/utils/family_logic.dart';

Debt _loan({double emi = 30000, String start = '2025-01-31', bool closed = false}) =>
    Debt(
      id: 'd1',
      name: 'Home loan',
      type: 'Home loan',
      principal: 1000000,
      rate: 9,
      emi: emi,
      startDate: start,
      payments: const [],
      closed: closed,
    );

Expense _exp(String payer, double amt, List<String> split) => Expense(
      id: '$payer$amt',
      date: '2026-11-20',
      desc: 'x',
      cat: 'Groceries',
      mem: payer,
      amt: amt,
      pay: 'UPI',
      split: split,
    );

void main() {
  test('addMonthsClamped keeps the day but never overflows a month', () {
    expect(addMonthsClamped(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
    expect(addMonthsClamped(DateTime(2028, 1, 31), 1), DateTime(2028, 2, 29));
    expect(addMonthsClamped(DateTime(2026, 11, 15), 3), DateTime(2027, 2, 15));
    expect(addMonthsClamped(DateTime(2026, 2, 28), 1, day: 31),
        DateTime(2026, 3, 31));
  });

  test('next EMI due: monthly on the start day, from the month after', () {
    final now = DateTime(2026, 11, 29);
    expect(nextEmiDue(_loan(start: '2025-01-05'), now), DateTime(2026, 12, 5));
    expect(nextEmiDue(_loan(start: '2025-01-29'), now), DateTime(2026, 11, 29));
    expect(nextEmiDue(_loan(start: '2025-01-31'), DateTime(2027, 2, 1)),
        DateTime(2027, 2, 28)); // short month
    expect(nextEmiDue(_loan(start: '2026-11-10'), now), DateTime(2026, 12, 10));
    expect(nextEmiDue(_loan(emi: 0), now), isNull);
    expect(nextEmiDue(_loan(closed: true), now), isNull);
    expect(nextEmiDue(_loan(start: ''), now), isNull);
  });

  test('premium due date advances by its frequency', () {
    expect(advancePremium('2026-12-15', 'Yearly'), '2027-12-15');
    expect(advancePremium('2026-12-15', 'Half-yearly'), '2027-06-15');
    expect(advancePremium('2026-11-30', 'Quarterly'), '2027-02-28');
    expect(advancePremium('2026-01-31', 'Monthly'), '2026-02-28');
  });

  test('family dates: this year, or next year once passed', () {
    final now = DateTime(2026, 11, 29);
    FamilyDate d(int m, int day) => FamilyDate(id: 'x', name: 'A', month: m, day: day);
    expect(nextOccurrence(d(12, 3), now), DateTime(2026, 12, 3));
    expect(nextOccurrence(d(11, 29), now), DateTime(2026, 11, 29)); // today
    expect(nextOccurrence(d(1, 10), now), DateTime(2027, 1, 10));
    expect(nextOccurrence(d(2, 29), DateTime(2026, 3, 1)),
        DateTime(2027, 2, 28)); // leap-day birthday in a normal year
  });

  test('budget level: 80% and 100% thresholds', () {
    expect(budgetLevel(700, 1000), 0);
    expect(budgetLevel(800, 1000), 80);
    expect(budgetLevel(999, 1000), 80);
    expect(budgetLevel(1000, 1000), 100);
    expect(budgetLevel(5000, 0), 0); // no budget, no alert
  });

  test('settle up: balances and fewest payments', () {
    // Gokul pays 900 for all three; Amma pays 300 split with Gokul.
    final exps = [
      _exp('Gokul', 900, ['Gokul', 'Amma', 'Brother']),
      _exp('Amma', 300, ['Amma', 'Gokul']),
      _exp('Brother', 500, const []), // not split: ignored
    ];
    final bal = settleBalances(exps, const []);
    expect(bal['Gokul'], closeTo(450, 0.01)); // +900 -300 -150
    expect(bal['Amma'], closeTo(-150, 0.01)); // +300 -300 -150
    expect(bal['Brother'], closeTo(-300, 0.01));
    expect(bal.values.fold(0.0, (s, v) => s + v), closeTo(0, 0.01));

    final pay = suggestPayments(bal);
    expect(pay.map((p) => '${p.from}->${p.to}:${p.amount.round()}').toSet(),
        {'Brother->Gokul:300', 'Amma->Gokul:150'});

    // After Brother pays 300, only Amma owes.
    final after = settleBalances(exps, [
      Settlement(id: 's', from: 'Brother', to: 'Gokul', amount: 300, date: '2026-11-21'),
    ]);
    expect(after.containsKey('Brother'), isFalse);
    expect(suggestPayments(after).single.from, 'Amma');
  });
}
