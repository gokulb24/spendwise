import '../models/debt.dart';
import '../models/payout.dart';
import 'format.dart';

/// A debt read from an Insurance Fund backup.
class ImportedDebt {
  final String name;
  final String type;
  final double principal;
  final double rate;
  final List<DebtPayment> payments; // all marked fromFund
  ImportedDebt(this.name, this.type, this.principal, this.rate, this.payments);
}

/// A goal read from an Insurance Fund backup.
class ImportedGoal {
  final String name;
  final double target;
  final double funded; // total set aside from the fund
  ImportedGoal(this.name, this.target, this.funded);
}

/// Everything in an Insurance Fund backup, ready to merge into SpendWise.
class InsuranceImport {
  final List<Payout> payouts;
  final List<ImportedDebt> debts;
  final List<ImportedGoal> goals;
  InsuranceImport(this.payouts, this.debts, this.goals);

  double get fundPaidToDebts =>
      debts.fold(0.0, (s, d) => s + d.payments.fold(0.0, (a, p) => a + p.amount));
}

double _amount(Object? v) {
  double? d;
  if (v is num) d = v.toDouble();
  if (v is String) d = double.tryParse(v.replaceAll(RegExp(r'[,\s₹]'), ''));
  return (d == null || !d.isFinite || d < 0) ? 0 : d;
}

String _text(Object? v) => v is String ? v.trim() : (v == null ? '' : '$v');

String _date(Object? v) {
  final s = _text(v);
  return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s) ? s : '';
}

List<Map<String, dynamic>> _maps(Object? v) => v is List
    ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
    : const [];

/// Guess a SpendWise debt type from a loan name ("Gold loan – 24% tranche").
String guessDebtType(String name) {
  final n = name.toLowerCase();
  for (final t in kDebtTypes) {
    if (t != 'Other' && n.contains(t.toLowerCase())) return t;
  }
  if (n.contains('gold')) return 'Gold loan';
  if (n.contains('home') || n.contains('house')) return 'Home loan';
  if (n.contains('car') || n.contains('vehicle')) return 'Car loan';
  if (n.contains('personal')) return 'Personal loan';
  if (n.contains('card')) return 'Credit card';
  return 'Other';
}

/// Pull an interest rate out of a name like "Personal loan (13%)".
double guessRate(String name) {
  final m = RegExp(r'(\d+(?:\.\d+)?)\s*%').firstMatch(name);
  return m == null ? 0 : (double.tryParse(m.group(1)!) ?? 0);
}

/// Parse an Insurance Fund backup (the JSON exported by the Insurance Fund
/// app or its web page). Throws [FormatException] if it isn't one.
InsuranceImport parseInsuranceBackup(Object? json) {
  if (json is! Map) throw const FormatException('Not an Insurance Fund backup.');
  final payoutsRaw = json['insurance'] ?? json['payouts'];
  if (payoutsRaw is! List && json['debts'] is! List) {
    throw const FormatException('Not an Insurance Fund backup.');
  }

  final payouts = <Payout>[
    for (final m in _maps(payoutsRaw))
      if (_text(m['name']).isNotEmpty || _amount(m['amount']) > 0)
        Payout(
          id: '',
          name: _text(m['name']).isEmpty ? 'Payout' : _text(m['name']),
          amount: _amount(m['amount']),
          status: PayoutStatus.parse(m['status']),
          date: _date(m['date']),
          note: _text(m['desc'] ?? m['note']),
        ),
  ];

  final debts = <ImportedDebt>[
    for (final m in _maps(json['debts']))
      if (_text(m['name']).isNotEmpty && _amount(m['original'] ?? m['target']) > 0)
        ImportedDebt(
          _text(m['name']),
          guessDebtType(_text(m['name'])),
          _amount(m['original'] ?? m['target']),
          guessRate(_text(m['name'])),
          [
            for (final p in _maps(m['payments']))
              if (_amount(p['amount']) > 0)
                DebtPayment(
                  date: _date(p['date']).isEmpty
                      ? todayIso()
                      : _date(p['date']),
                  amount: _amount(p['amount']),
                  note: _text(p['desc'] ?? p['note']),
                  fromFund: true,
                ),
          ],
        ),
  ];

  final goals = <ImportedGoal>[
    for (final m in _maps(json['goals']))
      if (_text(m['name']).isNotEmpty && _amount(m['original'] ?? m['target']) > 0)
        ImportedGoal(
          _text(m['name']),
          _amount(m['original'] ?? m['target']),
          _maps(m['payments']).fold(0.0, (s, p) => s + _amount(p['amount'])),
        ),
  ];

  return InsuranceImport(payouts, debts, goals);
}
