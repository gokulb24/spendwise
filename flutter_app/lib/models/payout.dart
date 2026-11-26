/// Status of an insurance / settlement payout.
enum PayoutStatus {
  received('Received'),
  progress('In progress'),
  pending('Pending');

  const PayoutStatus(this.label);
  final String label;

  static PayoutStatus parse(Object? v) => PayoutStatus.values
      .firstWhere((s) => s.name == v, orElse: () => PayoutStatus.pending);
}

/// Money expected from an insurance claim, pension arrear, settlement, etc.
/// Stored in `families/{id}/payouts/{id}`.
class Payout {
  final String id;
  final String name;
  final double amount;
  final PayoutStatus status;
  final String date; // yyyy-MM-dd received / expected, or '' if unknown
  final String note;

  Payout({
    required this.id,
    required this.name,
    required this.amount,
    required this.status,
    this.date = '',
    this.note = '',
  });

  bool get isReceived => status == PayoutStatus.received;

  factory Payout.fromMap(String id, Map<String, dynamic> m) => Payout(
        id: id,
        name: (m['name'] ?? '') as String,
        amount: ((m['amount'] ?? 0) as num).toDouble(),
        status: PayoutStatus.parse(m['status']),
        date: (m['date'] ?? '') as String,
        note: (m['note'] ?? '') as String,
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'amount': amount,
        'status': status.name,
        'date': date,
        'note': note,
      };
}
