import 'dart:math';

import 'package:intl/intl.dart';

final NumberFormat _inr = NumberFormat.decimalPattern('en_IN');

/// ₹ formatting for on-screen use.
String inr(num? n) => '₹${_inr.format((n ?? 0).round())}';

/// "Rs" formatting for PDFs (the built-in PDF font lacks the ₹ glyph).
String rs(num? n) => 'Rs ${_inr.format((n ?? 0).round())}';

/// YYYY-MM key for a date.
String ym(DateTime d) => DateFormat('yyyy-MM').format(d);

/// YYYY-MM key for an ISO date string (yyyy-MM-dd).
String ymStr(String isoDate) =>
    isoDate.length >= 7 ? isoDate.substring(0, 7) : isoDate;

/// Today as yyyy-MM-dd.
String todayIso() => DateFormat('yyyy-MM-dd').format(DateTime.now());

/// yyyy-MM-dd for any DateTime.
String ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// "01 Jul" short day label from an ISO date.
String fmtDay(String isoDate) {
  try {
    final d = DateTime.parse(isoDate);
    return DateFormat('dd MMM').format(d);
  } catch (_) {
    return isoDate;
  }
}

/// "July 2026" from a yyyy-MM key.
String monthLabel(String ymKey) {
  try {
    final d = DateTime.parse('$ymKey-01');
    return DateFormat('MMMM yyyy').format(d);
  } catch (_) {
    return ymKey;
  }
}

/// Add [n] months to a yyyy-MM key, returning yyyy-MM.
String addMonths(String ymKey, int n) {
  final parts = ymKey.split('-');
  final y = int.parse(parts[0]);
  final m = int.parse(parts[1]);
  final d = DateTime(y, m + n, 1);
  return DateFormat('yyyy-MM').format(d);
}

/// The financial-year-end month (March) for a given base yyyy-MM.
String fyEndYm(String base) {
  final parts = base.split('-');
  final y = int.parse(parts[0]);
  final m = int.parse(parts[1]);
  final endYear = m >= 4 ? y + 1 : y;
  return '$endYear-03';
}

/// The list of selectable months: current month → end of financial year,
/// plus EVERY month that already has expenses (past ones included, so old
/// months stay reachable), plus [currentMonth]. Newest first.
List<String> buildMonths(String currentMonth, Iterable<String> expenseMonths,
    {DateTime? now}) {
  final base = ym(now ?? DateTime.now());
  final set = <String>{base, currentMonth};
  var m = base;
  final end = fyEndYm(base);
  var guard = 0;
  while (m.compareTo(end) <= 0 && guard++ < 36) {
    set.add(m);
    m = addMonths(m, 1);
  }
  for (final em in expenseMonths) {
    if (RegExp(r'^\d{4}-\d{2}$').hasMatch(em)) set.add(em);
  }
  return set.toList()..sort((a, b) => b.compareTo(a));
}

/// Length of newly generated invite codes. Older families may still have
/// 6-character codes, which keep working.
const kInviteCodeLength = 8;

/// Generate an invite code from an unambiguous alphabet using a
/// cryptographically secure random source. The code is the secret that lets
/// someone join a family, so it must not be predictable.
String generateInviteCode([Random? random]) {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final rng = random ?? Random.secure();
  final sb = StringBuffer();
  for (var i = 0; i < kInviteCodeLength; i++) {
    sb.write(alphabet[rng.nextInt(alphabet.length)]);
  }
  return sb.toString();
}

/// "just now", "5m ago", "3h ago", "Yesterday", "24 Nov" for a timestamp.
String timeAgo(int ms, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  final diff = n.difference(t);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24 && t.day == n.day) return '${diff.inHours}h ago';
  final y = DateTime(n.year, n.month, n.day).subtract(const Duration(days: 1));
  if (t.year == y.year && t.month == y.month && t.day == y.day) {
    return 'Yesterday';
  }
  return DateFormat(t.year == n.year ? 'd MMM' : 'd MMM yyyy').format(t);
}

/// 1st, 2nd, 3rd, 4th … 31st.
String ordinal(int n) {
  if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

/// How a repeat frequency is shown: "Monthly", "Every 2 months"…
String frequencyName(String frequency) => switch (frequency) {
      'bimonthly' => 'Every 2 months',
      '' => '',
      _ => '${frequency[0].toUpperCase()}${frequency.substring(1)}',
    };

/// "every month on the 7th", "every Monday", "every year on 8 Jul"…
String repeatLabel(String frequency, DateTime next, int anchorDay) {
  final day = anchorDay > 28
      ? 'the ${ordinal(anchorDay)} (or the last day of shorter months)'
      : 'the ${ordinal(anchorDay)}';
  return switch (frequency) {
    'daily' => 'every day',
    'weekly' => 'every ${DateFormat('EEEE').format(next)}',
    'bimonthly' => 'every 2 months on $day',
    'quarterly' => 'every 3 months on $day',
    'yearly' => 'every year on ${DateFormat('d MMM').format(next)}',
    _ => 'every month on $day',
  };
}
