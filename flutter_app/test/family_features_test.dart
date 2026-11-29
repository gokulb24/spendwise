import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:family_expense_tracker/models/expense.dart';
import 'package:family_expense_tracker/models/family_extras.dart';
import 'package:family_expense_tracker/screens/money_hub_tab.dart';
import 'package:family_expense_tracker/screens/settle_up_screen.dart';
import 'package:family_expense_tracker/screens/shopping_screen.dart';
import 'package:family_expense_tracker/state/app_model.dart';
import 'package:family_expense_tracker/theme/app_theme.dart';
import 'package:family_expense_tracker/utils/format.dart';
import 'package:family_expense_tracker/widgets/expense_tile.dart';

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// Owner u1 (Gokul) and member u2 (Amma); tracked people Gokul, Amma, Brother.
Future<FakeFirebaseFirestore> _db({List<String> viewers = const []}) async {
  final db = FakeFirebaseFirestore();
  for (final u in ['u1', 'u2']) {
    await db.collection('users').doc(u).set({'familyId': 'fam1'});
  }
  await db.collection('families').doc('fam1').set({
    'name': 'Fam', 'ownerUid': 'u1', 'inviteCode': 'AAAA1111',
    'memberNames': ['Gokul', 'Amma', 'Brother'],
    'members': {
      'u1': {'name': 'Gokul', 'email': 'g@e.com'},
      'u2': {'name': 'Amma', 'email': 'a@e.com'},
    },
    'viewers': viewers,
  });
  return db;
}

AppModel _as(String uid, FakeFirebaseFirestore db) => AppModel(
      auth: MockFirebaseAuth(
          signedIn: true,
          mockUser: MockUser(uid: uid, email: '$uid@e.com', displayName: uid)),
      db: db,
    );

Expense _exp(String desc, double amt,
        {String mem = 'Gokul', String cat = 'Groceries', List<String> split = const [], String event = ''}) =>
    Expense(
      id: '',
      date: todayIso(),
      desc: desc,
      cat: cat,
      mem: mem,
      amt: amt,
      pay: 'UPI',
      split: split,
      event: event,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        (call) async => switch (call.method) {
              'areNotificationsEnabled' ||
              'canScheduleExactNotifications' ||
              'requestNotificationsPermission' =>
                true,
              _ => null,
            });
    m.setMockMethodCallHandler(
        const MethodChannel('flutter_timezone'), (call) async => null);
  });

  test('"added by" and the family activity feed', () async {
    final db = await _db();
    final me = _as('u1', db);
    final amma = _as('u2', db);
    await _settle();
    await me.addExpense(_exp('Milk', 60));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await amma.addExpense(_exp('Petrol', 500, mem: 'Amma'));
    await _settle();
    final feed = me.recentActivity(5);
    expect(feed.first.desc, 'Petrol'); // newest first
    expect(me.nameOfUid(feed.first.by), 'Amma');
    expect(me.nameOfUid(feed.last.by), 'Gokul');
    me.dispose();
    amma.dispose();
  });

  test('family activity shows only the month on the Dashboard', () async {
    final db = await _db();
    final me = _as('u1', db);
    await _settle();
    await me.addExpense(_exp('Milk', 60));
    // An old expense from two months ago, entered just now.
    final old = DateTime(DateTime.now().year, DateTime.now().month - 2, 15);
    await db.collection('families/fam1/expenses').add({
      'date': ymd(old), 'desc': 'September rent', 'cat': 'Housing / Rent',
      'mem': 'Gokul', 'amt': 15000, 'pay': 'UPI', 'by': 'u1',
      'at': DateTime.now().millisecondsSinceEpoch + 1000,
    });
    await _settle();
    me.setMonth(ym(DateTime.now()));
    expect(me.recentActivity(5).map((e) => e.desc), ['Milk']);
    me.dispose();
  });

  test('shared shopping list: add, tick, clear', () async {
    final db = await _db();
    final me = _as('u1', db);
    final amma = _as('u2', db);
    await _settle();
    await me.addShoppingItem('Rice');
    await _settle();
    expect(amma.shopping.single.name, 'Rice'); // everyone sees it
    await amma.setShoppingDone(amma.shopping.single.id, true);
    await _settle();
    expect(me.shopping.single.done, isTrue);
    expect(me.nameOfUid(me.shopping.single.doneBy), 'Amma');
    await me.clearBoughtItems();
    await _settle();
    expect(amma.shopping, isEmpty);
    me.dispose();
    amma.dispose();
  });

  test('allowance: set, used in alerts data, removed', () async {
    final db = await _db();
    final me = _as('u1', db);
    await _settle();
    await me.setAllowance('Brother', 2000);
    await _settle();
    expect(me.allowances['Brother'], 2000);
    await me.setAllowance('Brother', 0);
    await _settle();
    expect(me.allowances.containsKey('Brother'), isFalse);
    me.dispose();
  });

  test('events total their expenses across months', () async {
    final db = await _db();
    final me = _as('u1', db);
    await _settle();
    await me.saveEvent(FamilyEvent(id: '', name: 'Goa trip', budget: 20000, start: todayIso()));
    await _settle();
    final id = me.events.single.id;
    await me.addExpense(_exp('Flights', 12000, event: id));
    await me.addExpense(_exp('Hotel', 6000, event: id));
    await me.addExpense(_exp('Milk', 60));
    await _settle();
    expect(me.spentOnEvent(id), 18000);
    expect(me.expensesForEvent(id).length, 2);
    me.dispose();
  });

  test('policy: mark premium paid moves the date and adds the expense', () async {
    final db = await _db();
    final me = _as('u1', db);
    await _settle();
    await me.savePolicy(Policy(
        id: '', name: 'LIC Jeevan', premium: 12000, frequency: 'Yearly',
        nextDue: '2026-12-15', insured: 'Gokul'));
    await _settle();
    await me.markPremiumPaid(me.policies.single);
    await _settle();
    expect(me.policies.single.nextDue, '2027-12-15');
    final e = me.expenses.singleWhere((x) => x.desc == 'LIC Jeevan premium');
    expect(e.amt, 12000);
    expect(e.cat, 'Insurance');
    me.dispose();
  });

  test('coming up: bills, premiums and dates in the next 7 days', () async {
    final db = await _db();
    final me = _as('u1', db);
    await _settle();
    final in3 = DateTime.now().add(const Duration(days: 3));
    await me.savePolicy(Policy(id: '', name: 'Car insurance', premium: 9000, nextDue: ymd(in3)));
    await me.saveFamilyDate(FamilyDate(id: '', name: "Amma's birthday", month: in3.month, day: in3.day, year: 1965));
    await me.savePolicy(Policy(id: '', name: 'Far away', premium: 1, nextDue: ymd(DateTime.now().add(const Duration(days: 60)))));
    await _settle();
    final titles = me.upcoming().map((u) => u.title).toList();
    expect(titles, containsAll(['Car insurance premium', "Amma's birthday"]));
    expect(titles, isNot(contains('Far away premium')));
    final bday = me.upcoming().firstWhere((u) => u.kind == UpcomingKind.date);
    expect(bday.detail, 'Turns ${in3.year - 1965}');
    me.dispose();
  });

  test('important dates are private to whoever added them', () async {
    final db = await _db();
    // One saved back when dates were shared (no owner).
    await db.collection('families/fam1/dates').doc('old').set(
        {'name': 'Old shared', 'type': 'Birthday', 'month': 3, 'day': 4});
    final amma = _as('u2', db);
    final me = _as('u1', db);
    await _settle();
    await me.saveFamilyDate(FamilyDate(id: '', name: "Appa's birthday", month: 7, day: 8));
    await amma.saveFamilyDate(FamilyDate(id: '', name: 'Her friend', month: 1, day: 1));
    await _settle();
    // The family owner (me) adopted the old one; Amma sees only hers.
    expect(me.familyDates.map((d) => d.name).toSet(),
        {"Appa's birthday", 'Old shared'});
    expect(amma.familyDates.map((d) => d.name), ['Her friend']);
    expect(me.familyDates.every((d) => d.owner == 'u1'), isTrue);
    me.dispose();
    amma.dispose();
  });

  test('view-only member: flagged, owner can switch it', () async {
    final db = await _db(viewers: ['u2']);
    final me = _as('u1', db);
    final amma = _as('u2', db);
    await _settle();
    expect(amma.isViewer, isTrue);
    expect(amma.canEdit, isFalse);
    expect(me.canEdit, isTrue);
    await me.setViewer('u2', false);
    await _settle();
    expect(amma.canEdit, isTrue);
    me.dispose();
    amma.dispose();
  });

  testWidgets('settle up screen shows who pays whom', (tester) async {
    late AppModel me;
    await tester.runAsync(() async {
      me = _as('u1', await _db());
      await _settle();
      await me.addExpense(_exp('Groceries', 900, split: ['Gokul', 'Amma', 'Brother']));
      await _settle();
    });
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(ColorScheme.fromSeed(seedColor: kBrandSeed)),
      home: ChangeNotifierProvider<AppModel>.value(
          value: me, child: const SettleUpScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Suggested payments'), findsOneWidget);
    expect(find.text(inr(300)), findsNWidgets(2)); // Amma and Brother each owe 300
    expect(find.text('gets back ${inr(600)}'), findsOneWidget);
    expect(tester.takeException(), isNull);
    me.dispose();
  });

  testWidgets('expense form: split with family saves who shares it',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    late AppModel me;
    await tester.runAsync(() async {
      me = _as('u1', await _db());
      await _settle();
    });
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(ColorScheme.fromSeed(seedColor: kBrandSeed)),
      home: ChangeNotifierProvider<AppModel>.value(
        value: me,
        child: Scaffold(
          body: Builder(
              builder: (c) => TextButton(
                  onPressed: () => showEditExpense(c, me, null),
                  child: const Text('open'))),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Amount'), '600');
    await tester.enterText(find.widgetWithText(TextField, 'Description'), 'Dinner');
    final sw = find.byKey(const Key('splitSwitch'));
    await tester.ensureVisible(sw);
    await tester.tap(sw);
    await tester.pumpAndSettle();
    // Drop Brother: only Gokul (payer) and Amma share it.
    await tester.tap(find.widgetWithText(FilterChip, 'Brother'));
    await tester.pumpAndSettle();
    final add = find.widgetWithText(FilledButton, 'Add expense');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.runAsync(_settle);
    await tester.pumpAndSettle();
    final e = me.expenses.single;
    expect(e.split.toSet(), {'Gokul', 'Amma'});
    expect(me.balances['Amma'], closeTo(-300, 0.01));
    me.dispose();
  });

  testWidgets('shopping screen: type and add an item', (tester) async {
    late AppModel me;
    await tester.runAsync(() async {
      me = _as('u1', await _db());
      await _settle();
    });
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(ColorScheme.fromSeed(seedColor: kBrandSeed)),
      home: ChangeNotifierProvider<AppModel>.value(
          value: me, child: const ShoppingScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('shoppingAdd')), 'Milk 2 L');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.runAsync(_settle);
    await tester.pumpAndSettle();
    expect(find.text('Milk 2 L'), findsOneWidget);
    expect(find.text('To buy (1)'), findsOneWidget);
    expect(find.textContaining('Added by Gokul'), findsOneWidget);
    me.dispose();
  });

  testWidgets('MoneyHub is grouped into three sections', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    late AppModel me;
    await tester.runAsync(() async {
      me = _as('u1', await _db());
      await _settle();
    });
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(ColorScheme.fromSeed(seedColor: kBrandSeed)),
      home: ChangeNotifierProvider<AppModel>.value(
          value: me, child: const Scaffold(body: MoneyHubTab())),
    ));
    await tester.pumpAndSettle();
    for (final t in ['EVERYDAY', 'To-do', 'Shopping list', 'FAMILY',
      'Settle up', 'Events', 'Important dates']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    await tester.scrollUntilVisible(find.text('Investments'), 300);
    expect(find.text('SAVINGS & PROTECTION'), findsOneWidget);
    expect(find.text('Insurance policies'), findsOneWidget);
    expect(tester.takeException(), isNull);
    me.dispose();
  });
}
