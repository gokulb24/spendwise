/// What a piece of insurance-fund money was used for, other than paying a
/// loan or funding a goal (those live on the debt / goal itself).
enum FundUseKind {
  /// Spent outright, e.g. bought a bike.
  spend,

  /// Given to someone who should pay it back.
  lend;

  static FundUseKind parse(Object? v) =>
      v == 'lend' ? FundUseKind.lend : FundUseKind.spend;
}

/// Stored in `families/{id}/fundUses/{id}`.
class FundUse {
  final String id;
  final FundUseKind kind;

  /// What was bought (spend) or who the money was given to (lend).
  final String title;
  final double amount;
  final String date; // yyyy-MM-dd
  final String note;

  /// For a loan given: how much has come back so far.
  final double returned;

  FundUse({
    required this.id,
    required this.kind,
    required this.title,
    required this.amount,
    required this.date,
    this.note = '',
    this.returned = 0,
  });

  bool get isLend => kind == FundUseKind.lend;

  /// Money still out of the fund: the whole amount for a purchase, or what
  /// the person hasn't paid back yet for a loan given.
  double get stillOut =>
      isLend ? (amount - returned).clamp(0, double.infinity).toDouble() : amount;

  bool get isFullyReturned => isLend && returned >= amount;

  factory FundUse.fromMap(String id, Map<String, dynamic> m) => FundUse(
        id: id,
        kind: FundUseKind.parse(m['kind']),
        title: (m['title'] ?? '') as String,
        amount: ((m['amount'] ?? 0) as num).toDouble(),
        date: (m['date'] ?? '') as String,
        note: (m['note'] ?? '') as String,
        returned: ((m['returned'] ?? 0) as num).toDouble(),
      );

  Map<String, dynamic> toMap() => {
        'kind': kind.name,
        'title': title,
        'amount': amount,
        'date': date,
        if (note.isNotEmpty) 'note': note,
        if (isLend) 'returned': returned,
      };
}
