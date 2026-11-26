import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:family_expense_tracker/screens/dashboard_tab.dart';
import 'package:family_expense_tracker/state/app_model.dart';
import 'package:family_expense_tracker/theme/app_theme.dart';
import 'package:family_expense_tracker/utils/format.dart';

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<AppModel> _family({bool withExpense = false}) async {
  final auth = MockFirebaseAuth(
    signedIn: true,
    mockUser: MockUser(uid: 'u1', email: 'g@e.com', displayName: 'Gokul'),
  );
  final db = FakeFirebaseFirestore();
  final month = ym(DateTime.now());
  await db.collection('users').doc('u1').set({'familyId': 'fam1'});
  final fam = db.collection('families').doc('fam1');
  await fam.set({
    'name': 'Fam', 'ownerUid': 'u1', 'inviteCode': 'AAAA1111',
    'memberNames': ['Sujatha D', 'Gokul B'],
    'members': {'u1': {'name': 'Gokul', 'email': 'g@e.com'}},
  });
  await fam.collection('settings').doc('config').set({
    'incomeByMonth': {month: {'Sujatha D': 69000, 'Gokul B': 33000}},
    'budgetsByMonth': {month: {'Groceries': 12000, 'Dining Out': 8000}},
    'totalOverrideByMonth': {},
  });
  if (withExpense) {
    await fam.collection('expenses').add({
      'date': '$month-03', 'desc': 'Veg market', 'cat': 'Groceries',
      'mem': 'Gokul B', 'amt': 11000, 'pay': 'UPI', 'by': 'u1',
    });
  }
  final m = AppModel(auth: auth, db: db);
  await _settle();
  return m;
}

Future<void> _pump(WidgetTester tester, AppModel m) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(ColorScheme.fromSeed(seedColor: kBrandSeed)),
    home: Scaffold(
      body: ChangeNotifierProvider<AppModel>.value(
          value: m, child: const DashboardTab()),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('dashboard shows compact income/budget cards and no-spending card',
      (tester) async {
    late AppModel m;
    await tester.runAsync(() async => m = await _family());
    await _pump(tester, m);

    await tester.scrollUntilVisible(find.text('Income'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('₹1,02,000'), findsWidgets); // total income (also net savings KPI)
    expect(find.text('Sujatha · ₹69,000'), findsOneWidget);
    expect(find.text('Budgets'), findsOneWidget);
    expect(find.text('₹0 / ₹12,000'), findsOneWidget);
    // Editing moved off the dashboard: no text fields here any more.
    expect(find.byType(TextField), findsNothing);
    await tester.scrollUntilVisible(find.text('Spending'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('No expenses recorded yet'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Edit opens the full editor with the editable fields.
    final edit = find.widgetWithText(TextButton, 'Edit').first;
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.text('Income & budgets'), findsOneWidget);
    expect(find.byType(TextField), findsWidgets);
    expect(tester.takeException(), isNull);
    m.dispose();
  });

  testWidgets('budget bars turn to warning near the limit and charts appear',
      (tester) async {
    late AppModel m;
    await tester.runAsync(() async => m = await _family(withExpense: true));
    await _pump(tester, m);
    await tester.scrollUntilVisible(find.text('Budgets'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('₹11,000 / ₹12,000'), findsOneWidget);
    // Groceries (92%) is listed before Dining Out (0%).
    final g = tester.getTopLeft(find.text('Groceries').first).dy;
    final d = tester.getTopLeft(find.text('Dining Out').first).dy;
    expect(g < d, isTrue);
    await tester.scrollUntilVisible(find.text('Spending by Category'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('No expenses recorded yet'), findsNothing);
    expect(tester.takeException(), isNull);
    m.dispose();
  });
}
