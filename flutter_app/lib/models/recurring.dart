import '../utils/family_logic.dart';
import '../utils/format.dart';

const List<String> kFrequencies = [
  'daily',
  'weekly',
  'monthly',
  'bimonthly', // every 2 months
  'quarterly',
  'yearly',
];

/// A template that auto-generates expenses on a schedule.
/// Stored in `families/{id}/recurring/{id}`.
class Recurring {
  final String id;
  final String desc;
  final String cat;
  final String mem;
  final double amt;
  final String pay;
  final String frequency; // one of kFrequencies
  final String nextDate; // yyyy-MM-dd — next occurrence to generate
  final bool active;

  /// Day of the month it was set up for (e.g. 31). Kept so a bill on the
  /// 31st goes back to the 31st after shorter months instead of drifting.
  /// Null on older records: the day of [nextDate] is used.
  final int? day;

  int get anchorDay => day ?? (DateTime.tryParse(nextDate)?.day ?? 1);

  Recurring({
    required this.id,
    required this.desc,
    required this.cat,
    required this.mem,
    required this.amt,
    required this.pay,
    required this.frequency,
    required this.nextDate,
    required this.active,
    this.day,
  });

  factory Recurring.fromMap(String id, Map<String, dynamic> m) => Recurring(
        id: id,
        desc: (m['desc'] ?? '') as String,
        cat: (m['cat'] ?? '') as String,
        mem: (m['mem'] ?? '') as String,
        amt: ((m['amt'] ?? 0) as num).toDouble(),
        pay: (m['pay'] ?? '') as String,
        frequency: (m['frequency'] ?? 'monthly') as String,
        nextDate: (m['nextDate'] ?? todayIso()) as String,
        active: (m['active'] ?? true) as bool,
        day: (m['day'] as num?)?.toInt(),
      );

  Map<String, dynamic> toMap() => {
        'desc': desc,
        'cat': cat,
        'mem': mem,
        'amt': amt,
        'pay': pay,
        'frequency': frequency,
        'nextDate': nextDate,
        'active': active,
        if (day != null) 'day': day,
      };

  /// The date after [from] (yyyy-MM-dd) for this frequency. Monthly,
  /// every-2-months, quarterly and yearly keep [anchorDay] (default: from's day), clamped to
  /// the month's length: 31 Jan -> 28 Feb -> 31 Mar, never 3 Mar.
  static String advance(String from, String frequency, {int? anchorDay}) {
    final d = DateTime.parse(from);
    final day = anchorDay ?? d.day;
    final n = switch (frequency) {
      'daily' => d.add(const Duration(days: 1)),
      'weekly' => d.add(const Duration(days: 7)),
      'bimonthly' => addMonthsClamped(d, 2, day: day),
      'quarterly' => addMonthsClamped(d, 3, day: day),
      'yearly' => addMonthsClamped(d, 12, day: day),
      _ => addMonthsClamped(d, 1, day: day), // monthly
    };
    return ymd(n);
  }
}
