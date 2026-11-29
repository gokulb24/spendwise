import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:family_expense_tracker/screens/expenses_tab.dart';
import 'package:family_expense_tracker/state/app_model.dart';
import 'package:family_expense_tracker/theme/app_theme.dart';
import 'package:family_expense_tracker/utils/format.dart';

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

final _now = DateTime.now();
final _today = ymd(_now);
final _yesterday = ymd(_now.subtract(const Duration(days: 1)));
// Same day last month: a different month for the "all months" search.
final _lastMonth = ymd(DateTime(_now.year, _now.month - 1, 10));

/// Seeds a family with expenses. Note: if today is the 1st, "yesterday" is
/// in last month, so this test keeps today/yesterday checks tolerant.
Future<(AppModel, FakeFirebaseFirestore)> _family(
    {bool withExpenses = true}) async {
  final db = FakeFirebaseFirestore();
  await db.collection('users').doc('u1').set({'familyId': 'fam1'});
  await db.collection('families').doc('fam1').set({
    'name': 'Fam', 'ownerUid': 'u1', 'inviteCode': 'AAAA1111',
    'memberNames': ['Gokul', 'Amma'],
    'members': {'u1': {'name': 'Gokul', 'email': 'g@e.com'}},
  });
  if (withExpenses) {
    final col = db.collection('families/fam1/expenses');
    Future<void> add(String id, String date, String desc, String cat,
            String mem, num amt) =>
        col.doc(id).set({
          'date': date, 'desc': desc, 'cat': cat, 'mem': mem, 'amt': amt,
          'pay': 'UPI', 'by': 'u1',
        });
    await add('e1', _today, 'Milk', 'Groceries', 'Gokul', 60);
    await add('e2', _today, 'Petrol', 'Transport', 'Amma', 500);
    await add('e3', _yesterday, 'Vegetables', 'Groceries', 'Amma', 240);
    await add('e4', _lastMonth, 'House rent', 'Housing', 'Gokul', 15000);
  }
  final model = AppModel(
    auth: MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'u1', email: 'g@e.com', displayName: 'Gokul')),
    db: db,
  );
  await _settle();
  return (model, db);
}

late FakeFirebaseFirestore _db;

Future<AppModel> _pump(WidgetTester tester, {bool withExpenses = true}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  late AppModel m;
  await tester.runAsync(() async {
    final r = await _family(withExpenses: withExpenses);
    m = r.$1;
    _db = r.$2;
  });
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(ColorScheme.fromSeed(seedColor: kBrandSeed)),
    home: ChangeNotifierProvider<AppModel>.value(
      value: m,
      child: const Scaffold(body: ExpensesTab()),
    ),
  ));
  await tester.pumpAndSettle();
  return m;
}

void main() {
  testWidgets('groups by day with daily totals', (tester) async {
    final m = await _pump(tester);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text(inr(560)), findsOneWidget); // Milk + Petrol today
    if (_yesterday.substring(0, 7) == _today.substring(0, 7)) {
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('3 expenses'), findsOneWidget);
    }
    // Last month's rent isn't in this month's list.
    expect(find.text('House rent'), findsNothing);
    expect(tester.takeException(), isNull);
    m.dispose();
  });

  testWidgets('filter sheet: member + sort, chips can be removed',
      (tester) async {
    final m = await _pump(tester);
    await tester.tap(find.byTooltip('Filter and sort'));
    await tester.pumpAndSettle();
    expect(find.text('Filter & sort'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Amma'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Highest amount'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Show results'));
    await tester.tap(find.text('Show results'));
    await tester.pumpAndSettle();

    // Only Amma's, biggest first, with no day headings.
    expect(find.text('Milk'), findsNothing);
    expect(find.text('Today'), findsNothing);
    final petrol = tester.getTopLeft(find.text('Petrol')).dy;
    final veg = tester.getTopLeft(find.text('Vegetables'));
    if (_yesterday.substring(0, 7) == _today.substring(0, 7)) {
      expect(petrol < veg.dy, isTrue);
    }
    // Active filters show as chips; removing the member brings Milk back.
    expect(find.widgetWithText(InputChip, 'Amma'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.widgetWithText(InputChip, 'Amma'),
        matching: find.byTooltip('Remove filter')));
    await tester.pumpAndSettle();
    expect(find.text('Milk'), findsOneWidget);
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNothing);
    expect(find.text('Today'), findsOneWidget);
    m.dispose();
  });

  testWidgets('search: no match offers "Search all months"', (tester) async {
    final m = await _pump(tester);
    await tester.enterText(find.byKey(const Key('expenseSearch')), 'rent');
    await tester.pumpAndSettle();
    expect(find.text('No expenses match'), findsOneWidget);
    expect(find.text('Clear filters'), findsOneWidget);
    await tester.tap(find.text('Search all months'));
    await tester.pumpAndSettle();
    expect(find.text('House rent'), findsOneWidget);
    expect(find.widgetWithText(InputChip, 'All months'), findsOneWidget);
    m.dispose();
  });

  testWidgets('empty month says so and offers Add expense', (tester) async {
    final m = await _pump(tester, withExpenses: false);
    expect(find.text('No expenses in ${monthLabel(m.currentMonth)}'),
        findsOneWidget);
    expect(find.text('Add expense'), findsOneWidget);
    expect(find.text('Clear filters'), findsNothing);
    m.dispose();
  });

  testWidgets('swipe deletes at once and Undo restores it', (tester) async {
    final m = await _pump(tester);
    await tester.drag(find.text('Milk'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    await tester.runAsync(_settle);
    await tester.pumpAndSettle();
    expect(m.expenses.any((e) => e.desc == 'Milk'), isFalse);
    expect(find.textContaining('Deleted "Milk"'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(_settle);
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Same expense back (same id and who added it), not a copy. Read the doc
    // directly: the fake database doesn't re-list a re-created document.
    late Map<String, dynamic>? back;
    await tester.runAsync(() async {
      back = (await _db.doc('families/fam1/expenses/e1').get()).data();
    });
    expect(back?['desc'], 'Milk');
    expect(back?['amt'], 60);
    expect(back?['by'], 'u1');
    m.dispose();
  });

  testWidgets('long-press → Duplicate opens a new prefilled expense',
      (tester) async {
    final m = await _pump(tester);
    await tester.longPress(find.text('Petrol'));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    // Opens as a NEW expense, prefilled.
    expect(find.text('Add expense'), findsWidgets);
    expect(find.widgetWithText(TextField, 'Petrol'), findsOneWidget);
    expect(tester.takeException(), isNull);
    m.dispose();
  });
}
