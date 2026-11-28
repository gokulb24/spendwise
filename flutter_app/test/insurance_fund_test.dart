import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:family_expense_tracker/models/fund_use.dart';
import 'package:family_expense_tracker/models/payout.dart';
import 'package:family_expense_tracker/screens/debts_screen.dart';
import 'package:family_expense_tracker/screens/insurance_fund_screen.dart';
import 'package:family_expense_tracker/theme/app_theme.dart';
import 'package:family_expense_tracker/state/app_model.dart';
import 'package:family_expense_tracker/utils/insurance_import.dart';
import 'package:family_expense_tracker/utils/pdf_report.dart';

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// Same shape as a real Insurance Fund backup.
final _backup = {
  'total': 16300000,
  'insurance': [
    {'id': 'a', 'name': 'Family Benefit fund', 'amount': 500000, 'status': 'received', 'date': '2026-06-24', 'desc': 'Settled'},
    {'id': 'b', 'name': 'PLI', 'amount': 696725, 'status': 'received', 'date': '2026-08-20', 'desc': ''},
    {'id': 'c', 'name': 'SBI PAI', 'amount': 11000000, 'status': 'progress', 'date': '', 'desc': 'Claims in Progress'},
    {'id': 'd', 'name': 'MCOP', 'amount': 0, 'status': 'pending', 'date': '', 'desc': ''},
  ],
  'debts': [
    {'id': 'x', 'name': 'Gold loan – 24% tranche', 'original': 493000, 'payments': []},
    {'id': 'y', 'name': 'Personal loan (13%)', 'original': 1200000, 'payments': []},
    {
      'id': 'z',
      'name': 'Interest-free debt',
      'original': 900000,
      'payments': [
        {'id': 'p1', 'date': '2026-11-24', 'amount': 200000, 'desc': ''},
        {'id': 'p2', 'date': '2026-11-24', 'amount': 250000, 'desc': ''},
        {'id': 'p3', 'date': '2026-11-24', 'amount': 100000, 'desc': ''},
        {'id': 'p4', 'date': '2026-11-24', 'amount': 100000, 'desc': ''},
      ],
    },
  ],
  'goals': [
    {'id': 'g', 'name': '', 'original': 0, 'payments': []}, // empty: skipped
    {'id': 'h', 'name': 'Home', 'original': 2000000, 'payments': [{'amount': 50000}]},
  ],
};

Future<(AppModel, FakeFirebaseFirestore)> _family() async {
  final auth = MockFirebaseAuth(
    signedIn: true,
    mockUser: MockUser(uid: 'u1', email: 'g@e.com', displayName: 'Gokul'),
  );
  final db = FakeFirebaseFirestore();
  await db.collection('users').doc('u1').set({'familyId': 'fam1'});
  await db.collection('families').doc('fam1').set({
    'name': 'Fam', 'ownerUid': 'u1', 'inviteCode': 'AAAA1111',
    'memberNames': ['Gokul'],
    'members': {'u1': {'name': 'Gokul', 'email': 'g@e.com'}},
  });
  // The family already tracks this loan in SpendWise.
  await db.collection('families').doc('fam1').collection('debts').add({
    'name': 'Personal loan (13%)', 'type': 'Personal loan', 'principal': 1200000,
    'rate': 13, 'emi': 30000, 'startDate': '2025-01-01', 'payments': [
      {'date': '2026-10-05', 'amount': 30000}, // a normal EMI, not from the fund
    ], 'closed': false,
  });
  final model = AppModel(auth: auth, db: db);
  await _settle();
  return (model, db);
}

void main() {
  group('parseInsuranceBackup', () {
    test('reads payouts, loans and goals from a backup', () {
      final d = parseInsuranceBackup(_backup);
      expect(d.payouts.length, 4);
      expect(d.payouts.first.status, PayoutStatus.received);
      expect(d.debts.length, 3);
      final gold = d.debts.first;
      expect(gold.type, 'Gold loan');
      expect(gold.rate, 24);
      expect(d.debts[1].type, 'Personal loan');
      expect(d.debts[1].rate, 13);
      expect(d.debts[2].type, 'Other');
      expect(d.debts[2].payments.length, 4);
      expect(d.debts[2].payments.every((p) => p.fromFund), isTrue);
      expect(d.fundPaidToDebts, 650000);
      expect(d.goals.length, 1); // unnamed, zero-target goal skipped
      expect(d.goals.single.funded, 50000);
    });

    test('rejects files that are not backups', () {
      expect(() => parseInsuranceBackup([1, 2]), throwsFormatException);
      expect(() => parseInsuranceBackup({'foo': 1}), throwsFormatException);
    });

    test('tolerates bad numbers and statuses', () {
      final d = parseInsuranceBackup({
        'insurance': [
          {'name': 'X', 'amount': -5, 'status': 'weird'},
          {'name': 'Y', 'amount': '1,500'},
        ],
      });
      expect(d.payouts[0].amount, 0);
      expect(d.payouts[0].status, PayoutStatus.pending);
      expect(d.payouts[1].amount, 1500);
    });
  });

  test('import merges into SpendWise and is safe to repeat', () async {
    final (m, db) = await _family();
    final fam = db.collection('families').doc('fam1');

    final summary = await m.importInsuranceFund(parseInsuranceBackup(_backup));
    await _settle();
    expect(summary, contains('4 payouts added'));

    // Payouts and fund totals.
    expect(m.payouts.length, 4);
    expect(m.fundTotal, 500000 + 696725 + 11000000);
    expect(m.fundReceived, 1196725);
    expect(m.fundToDebts, 650000);
    expect(m.fundToGoals, 50000);
    expect(m.fundAvailable, 1196725 - 700000);

    // Existing loan was reused, not duplicated; its normal EMI is untouched.
    expect(m.debts.where((d) => d.name == 'Personal loan (13%)').length, 1);
    final pl = m.debts.firstWhere((d) => d.name == 'Personal loan (13%)');
    expect(pl.paid, 30000);
    expect(pl.paidFromFund, 0);

    // New loans were created with the fund repayments.
    final ifd = m.debts.firstWhere((d) => d.name == 'Interest-free debt');
    expect(ifd.paid, 650000);
    expect(ifd.paidFromFund, 650000);
    expect(ifd.outstanding, 250000);
    expect(m.debts.length, 3);

    // Import again: nothing doubles.
    final again = await m.importInsuranceFund(parseInsuranceBackup(_backup));
    await _settle();
    expect(again, contains('4 payouts updated'));
    expect(again, isNot(contains('repayments')));
    expect((await fam.collection('payouts').get()).docs.length, 4);
    expect(m.fundToDebts, 650000);
    expect(m.fundToGoals, 50000);
    expect(m.debts.length, 3);
    m.dispose();
  });

  test('allocating from the fund pays debts and funds goals', () async {
    final (m, db) = await _family();
    await m.savePayout(Payout(
        id: '', name: 'LIC', amount: 500000, status: PayoutStatus.received));
    await db.collection('families').doc('fam1').collection('goals').add(
        {'name': 'Wedding', 'type': 'savings', 'target': 300000, 'saved': 10000});
    await _settle();
    expect(m.fundAvailable, 500000);

    final loan = m.debts.single;
    await m.allocateToDebt(loan.id, 100000, '2026-11-26');
    final goal = m.goals.single;
    await m.allocateToGoal(goal.id, 50000);
    await _settle();

    expect(m.debts.single.paid, 130000);
    expect(m.debts.single.paidFromFund, 100000);
    expect(m.debts.single.payments.first.note, 'From insurance fund');
    expect(m.goals.single.saved, 60000);
    expect(m.goals.single.fundSaved, 50000);
    expect(m.fundAvailable, 350000);

    await m.unallocateFromGoal(goal.id, 999999); // clamps to the fund share
    await _settle();
    expect(m.goals.single.saved, 10000);
    expect(m.goals.single.fundSaved, 0);
    expect(m.fundAvailable, 400000);

    // Status changes keep totals right.
    await m.setPayoutStatus(m.payouts.single.id, PayoutStatus.pending);
    await _settle();
    expect(m.fundReceived, 0);
    expect(m.fundAvailable, -100000);
    m.dispose();
  });

  test('a new goal can be created and funded from the fund', () async {
    final (m, _) = await _family();
    await m.savePayout(Payout(
        id: '', name: 'LIC', amount: 500000, status: PayoutStatus.received));
    await m.createGoalFromFund('Education', 200000, 75000);
    await _settle();
    final g = m.goals.singleWhere((x) => x.name == 'Education');
    expect(g.target, 200000);
    expect(g.saved, 75000);
    expect(g.fundSaved, 75000);
    expect(m.fundAvailable, 425000);
    m.dispose();
  });

  test('insurance fund PDF report builds with payouts, loans and goals',
      () async {
    final (m, _) = await _family();
    await m.savePayout(Payout(
        id: '', name: 'LIC', amount: 500000, status: PayoutStatus.received,
        date: '2026-06-24'));
    await m.savePayout(Payout(
        id: '', name: 'SBI PAI', amount: 1100000, status: PayoutStatus.progress));
    await _settle();
    await m.allocateToDebt(m.debts.single.id, 100000, '2026-11-26');
    await m.createGoalFromFund('Car', 800000, 50000);
    await _settle();
    final bytes = await buildInsuranceFundReport(
        payouts: m.payouts, debts: m.debts, goals: m.goals);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(2000));

    // Also fine with nothing allocated.
    final empty = await buildInsuranceFundReport(
        payouts: m.payouts, debts: const [], goals: const []);
    expect(String.fromCharCodes(empty.take(5)), '%PDF-');
    m.dispose();
  });

  test('spending and lending come out of the fund; paybacks go back in',
      () async {
    final (m, _) = await _family();
    await m.savePayout(Payout(
        id: '', name: 'LIC', amount: 500000, status: PayoutStatus.received));
    await m.saveFundUse(FundUse(
        id: '', kind: FundUseKind.spend, title: 'Bike', amount: 95000,
        date: '2026-11-20', note: 'Honda Shine'));
    await m.saveFundUse(FundUse(
        id: '', kind: FundUseKind.lend, title: 'Ravi', amount: 40000,
        date: '2026-11-22'));
    await _settle();
    expect(m.fundSpent, 95000);
    expect(m.fundLentOut, 40000);
    expect(m.fundAvailable, 500000 - 95000 - 40000);

    final lend = m.fundUses.singleWhere((u) => u.isLend);
    await m.recordFundReturn(lend.id, 15000);
    await _settle();
    expect(m.fundLentOut, 25000);
    expect(m.fundAvailable, 500000 - 95000 - 25000);

    await m.recordFundReturn(lend.id, 999999); // clamps to what is owed
    await _settle();
    expect(m.fundUses.singleWhere((u) => u.isLend).isFullyReturned, isTrue);
    expect(m.fundLentOut, 0);

    final bytes = await buildInsuranceFundReport(
        payouts: m.payouts, debts: m.debts, goals: m.goals, uses: m.fundUses);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');

    await m.deleteFundUse(m.fundUses.singleWhere((u) => !u.isLend).id);
    await _settle();
    expect(m.fundSpent, 0);
    expect(m.fundAvailable, 500000);
    m.dispose();
  });

  test('tagging an existing repayment moves it into the fund', () async {
    final (m, _) = await _family();
    await m.savePayout(Payout(
        id: '', name: 'LIC', amount: 500000, status: PayoutStatus.received));
    await _settle();
    final loan = m.debts.single; // has one normal ₹30,000 EMI
    expect(m.fundToDebts, 0);

    await m.setDebtPaymentFromFund(loan.id, 0, true);
    await _settle();
    expect(m.debts.single.payments.single.fromFund, isTrue);
    expect(m.debts.single.payments.single.note, 'From insurance fund');
    expect(m.fundToDebts, 30000);
    expect(m.fundAvailable, 470000);
    expect(m.debts.single.paid, 30000); // the loan balance doesn't change

    await m.setDebtPaymentFromFund(loan.id, 0, false);
    await _settle();
    expect(m.debts.single.payments.single.fromFund, isFalse);
    expect(m.debts.single.payments.single.note, '');
    expect(m.fundToDebts, 0);
    m.dispose();
  });

  testWidgets('Record payment offers the fund switch and tags the payment',
      (tester) async {
    late AppModel m;
    await tester.runAsync(() async {
      m = (await _family()).$1;
      await m.savePayout(Payout(
          id: '', name: 'LIC', amount: 500000, status: PayoutStatus.received));
      await _settle();
    });
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(ColorScheme.fromSeed(seedColor: kBrandSeed)),
      home: ChangeNotifierProvider<AppModel>.value(
          value: m, child: const DebtsScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record payment'));
    await tester.pumpAndSettle();
    expect(find.text('Paid from insurance fund'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '25000');
    await tester.tap(find.text('Paid from insurance fund'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Save'));
      await _settle();
    });
    await tester.pumpAndSettle();
    final pays = m.debts.single.payments;
    expect(pays.length, 2);
    expect(pays.where((p) => p.fromFund).single.amount, 25000);
    expect(m.fundToDebts, 25000);
    expect(tester.takeException(), isNull);
    m.dispose();
  });

  for (final dark in [false, true]) {
    testWidgets('Insurance fund screen renders on a phone (dark: $dark)',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      late AppModel m;
      await tester.runAsync(() async {
        final r = await _family();
        m = r.$1;
        await m.importInsuranceFund(parseInsuranceBackup(_backup));
        await _settle();
      });
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(ColorScheme.fromSeed(
            seedColor: kBrandSeed,
            brightness: dark ? Brightness.dark : Brightness.light)),
        home: ChangeNotifierProvider<AppModel>.value(
            value: m, child: const InsuranceFundScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('AVAILABLE CASH'), findsOneWidget);
      expect(find.text(inrForTest(1196725 - 700000)), findsOneWidget);
      expect(find.text('Where the money goes'), findsOneWidget);
      // Top bar: PDF button, and import tucked into the ⋮ menu.
      expect(find.byTooltip('Download PDF report'), findsOneWidget);
      expect(find.byIcon(Icons.file_download_outlined), findsNothing);
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      expect(find.text('Import Insurance Fund backup'), findsOneWidget);
      await tester.tapAt(const Offset(5, 300)); // close the menu
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Paid from the fund'), 300);
      expect(find.text('Interest-free debt'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Allocate sheet opens (its own "Available cash:" line proves it).
      final btn = find.widgetWithText(FilledButton, 'Use money from the fund');
      await tester.scrollUntilVisible(btn, 200);
      await tester.ensureVisible(btn);
      await tester.pumpAndSettle();
      await tester.tap(btn, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.textContaining('Available cash:'), findsOneWidget);
      expect(find.text('Pay a loan'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Fund a goal -> New goal… shows a clearly labelled name box.
      await tester.tap(find.text('Fund a goal'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New goal…').last);
      await tester.pumpAndSettle();
      expect(find.text('What is this goal for?'), findsOneWidget);
      expect(find.text('Amount to put in now'), findsOneWidget);

      // A number typed as the name is caught, not saved as a goal.
      await tester.enterText(find.byKey(const Key('newGoalName')), '120000');
      final allocate = find.widgetWithText(FilledButton, 'Save');
      await tester.ensureVisible(allocate);
      await tester.tap(allocate);
      await tester.pumpAndSettle();
      expect(find.textContaining('This is the name'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('newGoalName')), 'Education');
      await tester.enterText(find.byKey(const Key('allocAmount')), '50000');
      await tester.ensureVisible(allocate);
      await tester.tap(allocate);
      await tester.runAsync(_settle);
      await tester.pumpAndSettle();
      final g = m.goals.singleWhere((x) => x.name == 'Education');
      expect(g.fundSaved, 50000);
      expect(g.target, 50000);
      expect(tester.takeException(), isNull);

      // Spent on something: "I bought a bike".
      await tester.ensureVisible(btn);
      await tester.pumpAndSettle();
      await tester.tap(btn, warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spent on something'));
      await tester.pumpAndSettle();
      expect(find.text('What did you buy or pay for?'), findsOneWidget);
      await tester.tap(allocate);
      await tester.pumpAndSettle();
      expect(find.text('Type what you bought, like Bike'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('title-spend')), 'Bike');
      await tester.enterText(find.byKey(const Key('allocAmount')), '95000');
      await tester.ensureVisible(allocate);
      await tester.tap(allocate);
      await tester.runAsync(_settle);
      await tester.pumpAndSettle();
      expect(m.fundSpent, 95000);
      await tester.scrollUntilVisible(find.text('Bike'), 200);
      expect(find.text('Bike'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tap the entry -> edit it into money lent to Ravi, half paid back.
      await tester.tap(find.text('Bike'));
      await tester.pumpAndSettle();
      expect(find.text('Edit purchase'), findsOneWidget);
      await tester.tap(find.text('Lent'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('editTitle')), 'Ravi');
      await tester.enterText(find.byKey(const Key('editAmount')), '40000');
      await tester.enterText(find.byKey(const Key('editReturned')), '50000');
      final saveEdit = find.widgetWithText(FilledButton, 'Save changes');
      await tester.ensureVisible(saveEdit);
      await tester.tap(saveEdit);
      await tester.pumpAndSettle();
      expect(find.text("Can't be more than the amount given"), findsOneWidget);
      await tester.enterText(find.byKey(const Key('editReturned')), '20000');
      await tester.ensureVisible(saveEdit);
      await tester.tap(saveEdit);
      await tester.runAsync(_settle);
      await tester.pumpAndSettle();
      expect(m.fundSpent, 0);
      expect(m.fundLentOut, 20000);
      expect(m.fundUses.single.title, 'Ravi');
      expect(find.text('Lent to Ravi'), findsOneWidget);
      expect(tester.takeException(), isNull);
      m.dispose();
    });
  }
}

String inrForTest(num n) => '₹${n.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+\d$)'), (x) => '${x[1]},')}';
