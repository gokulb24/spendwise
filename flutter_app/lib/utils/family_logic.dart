// Pure calculations for the family features (no Flutter, no Firestore), so
// they can be unit-tested: due dates, budget alert levels, settle-up.

import '../models/debt.dart';
import '../models/expense.dart';
import '../models/family_extras.dart';

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

int _daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// [d] moved by [months], keeping [day] (default d.day) but clamped to the
/// month's length (31 Jan + 1 month = 28/29 Feb).
DateTime addMonthsClamped(DateTime d, int months, {int? day}) {
  final total = d.month - 1 + months;
  final y = d.year + (total ~/ 12) - (total < 0 && total % 12 != 0 ? 1 : 0);
  final m = ((total % 12) + 12) % 12 + 1;
  final want = day ?? d.day;
  return DateTime(y, m, want.clamp(1, _daysInMonth(y, m)));
}

/// Next EMI due date for a loan: monthly, on the day of the month the loan
/// started, first due the month after it started. Null when there is no EMI,
/// it's paid off, or the start date is unknown.
DateTime? nextEmiDue(Debt d, DateTime now) {
  if (d.emi <= 0 || d.isFullyPaid) return null;
  final start = DateTime.tryParse(d.startDate);
  if (start == null) return null;
  final today = _dateOnly(now);
  var due = addMonthsClamped(start, 1, day: start.day);
  var guard = 0;
  while (due.isBefore(today) && guard++ < 1200) {
    due = addMonthsClamped(due, 1, day: start.day);
  }
  return due;
}

/// The premium date after [nextDue] for [frequency] (a kPremiumFrequencies key).
String advancePremium(String nextDue, String frequency) {
  final d = DateTime.tryParse(nextDue) ?? DateTime.now();
  final months = kPremiumFrequencies[frequency] ?? 12;
  final n = addMonthsClamped(d, months);
  return '${n.year.toString().padLeft(4, '0')}-'
      '${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

/// This year's (or next year's, if it has passed) occurrence of a yearly date.
DateTime nextOccurrence(FamilyDate f, DateTime now) {
  final today = _dateOnly(now);
  DateTime on(int year) =>
      DateTime(year, f.month, f.day.clamp(1, _daysInMonth(year, f.month)));
  final thisYear = on(today.year);
  return thisYear.isBefore(today) ? on(today.year + 1) : thisYear;
}

/// Budget alert level: 100 when the budget is used up, 80 when nearly, else 0.
int budgetLevel(double spent, double budget) {
  if (budget <= 0) return 0;
  final r = spent / budget;
  if (r >= 1) return 100;
  if (r >= 0.8) return 80;
  return 0;
}

/// Who is owed / owes, from split expenses and settlements. Positive = the
/// member is owed money; negative = they owe. Sums to ~0.
Map<String, double> settleBalances(
    List<Expense> expenses, List<Settlement> settlements) {
  final bal = <String, double>{};
  void add(String who, double v) => bal[who] = (bal[who] ?? 0) + v;
  for (final e in expenses) {
    if (!e.isSplit) continue;
    final share = e.amt / e.split.length;
    add(e.mem, e.amt); // the payer fronted the whole amount
    for (final who in e.split) {
      add(who, -share); // everyone (payer included) owes their share
    }
  }
  for (final s in settlements) {
    add(s.from, s.amount); // paying back reduces what you owe
    add(s.to, -s.amount);
  }
  bal.removeWhere((_, v) => v.abs() < 0.5);
  return bal;
}

/// Fewest payments that settle everyone: largest debtor pays largest
/// creditor, repeatedly. Amounts rounded to whole rupees.
List<({String from, String to, double amount})> suggestPayments(
    Map<String, double> balances) {
  final owed = balances.entries
      .where((e) => e.value > 0.5)
      .map((e) => [e.key, e.value])
      .toList();
  final owes = balances.entries
      .where((e) => e.value < -0.5)
      .map((e) => [e.key, -e.value])
      .toList();
  final out = <({String from, String to, double amount})>[];
  int byAmount(List a, List b) => (b[1] as double).compareTo(a[1] as double);
  while (owed.isNotEmpty && owes.isNotEmpty) {
    owed.sort(byAmount);
    owes.sort(byAmount);
    final c = owed.first, d = owes.first;
    final amt = (c[1] as double) < (d[1] as double)
        ? c[1] as double
        : d[1] as double;
    if (amt.round() >= 1) {
      out.add((from: d[0] as String, to: c[0] as String, amount: amt.roundToDouble()));
    }
    c[1] = (c[1] as double) - amt;
    d[1] = (d[1] as double) - amt;
    if ((c[1] as double) < 0.5) owed.removeAt(0);
    if ((d[1] as double) < 0.5) owes.removeAt(0);
  }
  return out;
}
