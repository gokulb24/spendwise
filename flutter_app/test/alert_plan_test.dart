import 'package:flutter_test/flutter_test.dart';

import 'package:family_expense_tracker/models/family_extras.dart';
import 'package:family_expense_tracker/models/recurring.dart';
import 'package:family_expense_tracker/services/notification_service.dart';
import 'package:family_expense_tracker/utils/alert_plan.dart';
import 'package:family_expense_tracker/utils/format.dart';

final _now = DateTime(2026, 11, 29, 10);

List<PlannedAlert> _bill(String freq, DateTime next, int day) => billAlerts(
      key: 'bill:x',
      name: 'Rent',
      detail: '₹15,000',
      frequency: freq,
      next: next,
      anchorDay: day,
      now: _now,
    );

void main() {
  group('bills & EMIs', () {
    test('monthly on the 7th repeats by itself: day before + on the day', () {
      final a = _bill('monthly', DateTime(2026, 12, 7), 7);
      expect(a, hasLength(2));
      expect(a.every((x) => x.repeat == AlertRepeat.monthly), isTrue);
      final before = a.firstWhere((x) => x.title == 'Rent due tomorrow');
      final day = a.firstWhere((x) => x.title == 'Rent due today');
      expect(before.when, DateTime(2026, 12, 6, 9));
      expect(day.when, DateTime(2026, 12, 7, 9));
    });

    test('monthly on the 31st books each month, last day of short months', () {
      final a = _bill('monthly', DateTime(2026, 12, 31), 31);
      expect(a, hasLength(24)); // 12 months x 2
      expect(a.every((x) => x.repeat == AlertRepeat.none), isTrue);
      final days = a
          .where((x) => x.title.endsWith('today'))
          .map((x) => x.when)
          .toList();
      expect(days, containsAll([
        DateTime(2026, 12, 31, 9),
        DateTime(2027, 2, 28, 9), // February has no 31st
        DateTime(2027, 3, 31, 9), // back to the 31st
        DateTime(2027, 4, 30, 9),
      ]));
    });

    test('monthly on the 1st: on-the-day repeats; day before varies', () {
      final a = _bill('monthly', DateTime(2026, 12, 1), 1);
      final day = a.where((x) => x.title.endsWith('today')).toList();
      expect(day.single.repeat, AlertRepeat.monthly);
      final befores = a.where((x) => x.title.endsWith('tomorrow')).toList();
      expect(befores, hasLength(12));
      expect(befores.map((x) => x.when),
          containsAll([DateTime(2026, 11, 30, 9), DateTime(2027, 2, 28, 9)]));
    });

    test('every 2 months on the 31st: six due dates booked, clamped', () {
      final a = _bill('bimonthly', DateTime(2026, 12, 31), 31);
      expect(a, hasLength(12)); // 6 due dates x 2
      final days = a
          .where((x) => x.title.endsWith('today'))
          .map((x) => x.when)
          .toList();
      expect(days, [
        DateTime(2026, 12, 31, 9),
        DateTime(2027, 2, 28, 9),
        DateTime(2027, 4, 30, 9),
        DateTime(2027, 6, 30, 9),
        DateTime(2027, 8, 31, 9),
        DateTime(2027, 10, 31, 9),
      ]);
    });

    test('a bill that starts months from now does not ring early', () {
      final a = _bill('monthly', DateTime(2027, 2, 7), 7);
      expect(a.every((x) => x.repeat == AlertRepeat.none), isTrue);
      expect(a.map((x) => x.when).reduce((p, c) => p.isBefore(c) ? p : c),
          DateTime(2027, 2, 6, 9));
    });

    test('weekly and yearly repeat by themselves; 29 Feb does not', () {
      final w = _bill('weekly', DateTime(2026, 12, 1), 1);
      expect(w.map((x) => x.repeat).toSet(), {AlertRepeat.weekly});
      final y = _bill('yearly', DateTime(2027, 3, 15), 15);
      expect(y.map((x) => x.repeat).toSet(), {AlertRepeat.yearly});
      final leap = _bill('yearly', DateTime(2028, 2, 29), 29);
      expect(leap.map((x) => x.repeat).toSet(), {AlertRepeat.none});
    });
  });

  group('family dates', () {
    test("father's birthday on 8 July reminds every year", () {
      final a = familyDateAlerts(
          FamilyDate(id: 'd', name: "Appa's birthday", month: 7, day: 8), _now);
      expect(a, hasLength(2));
      expect(a.every((x) => x.repeat == AlertRepeat.yearly), isTrue);
      expect(a.map((x) => x.when).toSet(),
          {DateTime(2027, 7, 7, 19), DateTime(2027, 7, 8, 8)});
    });

    test('29 February: each year booked, 28 Feb in normal years', () {
      final a = familyDateAlerts(
          FamilyDate(id: 'd', name: 'Leap', month: 2, day: 29), _now);
      expect(a.every((x) => x.repeat == AlertRepeat.none), isTrue);
      final days = a.where((x) => x.title.startsWith('Today')).map((x) => x.when);
      expect(days, containsAll([DateTime(2027, 2, 28, 8), DateTime(2028, 2, 29, 8)]));
    });

    test('1 March: the evening-before is booked yearly by date', () {
      final a = familyDateAlerts(
          FamilyDate(id: 'd', name: 'X', month: 3, day: 1), _now);
      expect(a.where((x) => x.repeat == AlertRepeat.yearly), hasLength(1));
      final eves = a.where((x) => x.title.endsWith('tomorrow')).map((x) => x.when);
      expect(eves, containsAll([DateTime(2027, 2, 28, 19), DateTime(2028, 2, 29, 19)]));
    });
  });

  test('recurring dates no longer drift after short months', () {
    var d = '2027-01-31';
    final seen = <String>[];
    for (var i = 0; i < 4; i++) {
      d = Recurring.advance(d, 'monthly', anchorDay: 31);
      seen.add(d);
    }
    expect(seen, ['2027-02-28', '2027-03-31', '2027-04-30', '2027-05-31']);
    expect(Recurring.advance('2028-02-29', 'yearly', anchorDay: 29), '2029-02-28');
    expect(Recurring.advance('2026-12-07', 'bimonthly'), '2027-02-07');
    expect(Recurring.advance('2027-02-28', 'bimonthly', anchorDay: 31), '2027-04-30');
    expect(repeatLabel('bimonthly', DateTime(2027, 2, 7), 7),
        'every 2 months on the 7th');
    expect(frequencyName('bimonthly'), 'Every 2 months');
    expect(frequencyName('quarterly'), 'Quarterly');
    expect(Recurring.advance('2031-02-28', 'yearly', anchorDay: 29), '2032-02-29');
  });
}
