// Turns bills, EMIs and family dates into scheduled notifications.
//
// Where the phone can repeat a reminder by itself forever, it does (a bill
// on the 7th, a birthday on 8 July). Android's built-in repeat can't express
// "the 31st, or the last day of shorter months" or "29 February", and would
// skip those months/years, so those get each upcoming date booked one by one
// (renewed every time the app opens).

import '../models/family_extras.dart';
import '../services/notification_service.dart';
import 'family_logic.dart';
import 'format.dart';

const _billHour = 9; // bills & EMIs: 9 am the day before and on the day
const _dateEveHour = 19; // family dates: 7 pm the evening before
const _dateDayHour = 8; // ...and 8 am on the day

DateTime _at(DateTime d, int hour) => DateTime(d.year, d.month, d.day, hour);
DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// First date on/after [from] that falls on [anchorDay] (clamped to short
/// months), e.g. the 31st -> 30 Nov.
DateTime _nextMonthly(DateTime from, int anchorDay) {
  final f = _day(from);
  final thisMonth = addMonthsClamped(DateTime(f.year, f.month, 1), 0, day: anchorDay);
  return thisMonth.isBefore(f)
      ? addMonthsClamped(DateTime(f.year, f.month, 1), 1, day: anchorDay)
      : thisMonth;
}

/// Reminders for a repeating bill or EMI: "due tomorrow" (9 am the day
/// before) and "due today" (9 am on the day).
///
/// [next] is the next due date, [anchorDay] the day of the month it was set
/// up for, [frequency] one of daily/weekly/monthly/bimonthly/quarterly/yearly.
List<PlannedAlert> billAlerts({
  required String key,
  required String name,
  required String detail,
  required String frequency,
  required DateTime next,
  required int anchorDay,
  required DateTime now,
}) {
  final today = _day(now);
  next = _day(next);
  PlannedAlert before(DateTime due, String k, [AlertRepeat r = AlertRepeat.none]) =>
      PlannedAlert(
          key: '$key:$k:before',
          when: _at(due.subtract(const Duration(days: 1)), _billHour),
          title: '$name due tomorrow',
          body: detail,
          repeat: r);
  PlannedAlert onDay(DateTime due, String k, [AlertRepeat r = AlertRepeat.none]) =>
      PlannedAlert(
          key: '$key:$k:day',
          when: _at(due, _billHour),
          title: '$name due today',
          body: detail,
          repeat: r);

  // Book each of the next [count] due dates individually.
  List<PlannedAlert> oneByOne(int count, DateTime Function(DateTime) step) {
    final out = <PlannedAlert>[];
    var d = next;
    for (var i = 0; i < count; i++) {
      out
        ..add(before(d, ymd(d)))
        ..add(onDay(d, ymd(d)));
      d = step(d);
    }
    return out;
  }

  switch (frequency) {
    case 'daily':
      return [onDay(next, 'daily', AlertRepeat.daily)];
    case 'weekly':
      // Repeat on the weekday, unless the first due date is more than a
      // week away (then the phone would also ring before it starts).
      if (!next.isAfter(today.add(const Duration(days: 7)))) {
        return [
          before(next, 'weekly', AlertRepeat.weekly),
          onDay(next, 'weekly', AlertRepeat.weekly),
        ];
      }
      return oneByOne(8, (d) => d.add(const Duration(days: 7)));
    case 'bimonthly':
      return oneByOne(6, (d) => addMonthsClamped(d, 2, day: anchorDay));
    case 'quarterly':
      return oneByOne(4, (d) => addMonthsClamped(d, 3, day: anchorDay));
    case 'yearly':
      final fixed = !(next.month == 2 && next.day == 29) &&
          !(next.month == 3 && next.day == 1) && // day before is 28/29 Feb
          !next.isAfter(addMonthsClamped(today, 12));
      if (fixed) {
        return [
          before(next, 'yearly', AlertRepeat.yearly),
          onDay(next, 'yearly', AlertRepeat.yearly),
        ];
      }
      return oneByOne(3, (d) => addMonthsClamped(d, 12, day: anchorDay));
    case 'monthly':
    default:
      // The phone's monthly repeat works for days 1-28 (every month has
      // them) when the series has already started.
      final natural = !next.isAfter(_nextMonthly(today, anchorDay));
      if (natural && anchorDay <= 28) {
        return [
          onDay(next, 'monthly', AlertRepeat.monthly),
          // The day before the 1st is the last day of the previous month,
          // which varies, so book that one month by month.
          if (anchorDay >= 2)
            before(next, 'monthly', AlertRepeat.monthly)
          else
            ...oneByOne(12, (d) => addMonthsClamped(d, 1, day: anchorDay))
                .where((a) => a.key.endsWith(':before')),
        ];
      }
      return oneByOne(12, (d) => addMonthsClamped(d, 1, day: anchorDay));
  }
}

/// Reminders for a yearly family date: the evening before and the morning of,
/// every year.
List<PlannedAlert> familyDateAlerts(FamilyDate f, DateTime now) {
  final next = nextOccurrence(f, now);
  final eveTitle = '${f.name} is tomorrow';
  final eveBody = '${f.type} · ${fmtDay(ymd(next))}';
  final dayTitle = 'Today: ${f.name}';
  final dayBody = f.type == 'Birthday' ? "Don't forget to wish them!" : f.type;
  final leapDay = f.month == 2 && f.day == 29;
  final firstOfMarch = f.month == 3 && f.day == 1; // eve is 28 or 29 Feb

  // Each of the next 4 years individually (for dates the phone can't repeat).
  List<PlannedAlert> years(bool eve) => [
        for (var i = 0; i < 4; i++)
          () {
            final d = nextOccurrence(
                f, DateTime(next.year + i, next.month, next.day.clamp(1, 28)));
            return eve
                ? PlannedAlert(
                    key: 'date:${f.id}:${ymd(d)}:eve',
                    when: _at(d.subtract(const Duration(days: 1)), _dateEveHour),
                    title: eveTitle,
                    body: '${f.type} · ${fmtDay(ymd(d))}')
                : PlannedAlert(
                    key: 'date:${f.id}:${ymd(d)}:day',
                    when: _at(d, _dateDayHour),
                    title: dayTitle,
                    body: dayBody);
          }(),
      ];

  return [
    if (leapDay || firstOfMarch)
      ...years(true)
    else
      PlannedAlert(
          key: 'date:${f.id}:eve',
          when: _at(next.subtract(const Duration(days: 1)), _dateEveHour),
          title: eveTitle,
          body: eveBody,
          repeat: AlertRepeat.yearly),
    if (leapDay)
      ...years(false)
    else
      PlannedAlert(
          key: 'date:${f.id}:day',
          when: _at(next, _dateDayHour),
          title: dayTitle,
          body: dayBody,
          repeat: AlertRepeat.yearly),
  ];
}
