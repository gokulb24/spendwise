import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:family_expense_tracker/models/todo.dart';
import 'package:family_expense_tracker/screens/todo_screen.dart';
import 'package:family_expense_tracker/state/app_model.dart';
import 'package:family_expense_tracker/theme/app_theme.dart';
import 'package:family_expense_tracker/utils/format.dart';

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// A family with an owner (u1, Gokul) and a member (u2, Brother), sharing one
/// database. Optionally seeded with old shared reminders.
Future<FakeFirebaseFirestore> _db({bool oldReminders = false}) async {
  final db = FakeFirebaseFirestore();
  await db.collection('users').doc('u1').set({'familyId': 'fam1'});
  await db.collection('users').doc('u2').set({'familyId': 'fam1'});
  await db.collection('families').doc('fam1').set({
    'name': 'Fam', 'ownerUid': 'u1', 'inviteCode': 'AAAA1111',
    'memberNames': ['Gokul', 'Brother'],
    'members': {
      'u1': {'name': 'Gokul', 'email': 'g@e.com'},
      'u2': {'name': 'Brother', 'email': 'b@e.com'},
    },
  });
  if (oldReminders) {
    await db.collection('families/fam1/reminders').doc('r1').set({
      'title': 'Pay phone bill', 'note': '', 'date': '2026-12-01',
      'hour': 10, 'minute': 0, 'done': false,
    });
  }
  return db;
}

AppModel _as(String uid, String name, FakeFirebaseFirestore db) => AppModel(
      auth: MockFirebaseAuth(
          signedIn: true,
          mockUser: MockUser(uid: uid, email: '$uid@e.com', displayName: name)),
      db: db,
    );

Todo _todo(String title, DateTime when) => Todo(
      id: '',
      owner: '',
      title: title,
      note: '',
      date: ymd(when),
      hour: when.hour,
      minute: when.minute,
      done: false,
    );

void main() {
  // Tests run as "Android", so the app talks to the phone's notification
  // system. Stand in for it: notifications allowed, exact alarms allowed.
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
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

  test('to-dos are private: each person only sees their own', () async {
    final db = await _db();
    final me = _as('u1', 'Gokul', db);
    final brother = _as('u2', 'Brother', db);
    await _settle();

    final later = DateTime.now().add(const Duration(hours: 2));
    await me.saveTodo(_todo('Pay rent', later));
    await brother.saveTodo(_todo('Gym', later));
    await _settle();

    expect(me.todos.map((t) => t.title), ['Pay rent']);
    expect(me.todos.single.owner, 'u1');
    expect(brother.todos.map((t) => t.title), ['Gym']);

    me.dispose();
    brother.dispose();
  });

  test("today's plan: overdue + today's open to-dos, in time order", () async {
    final db = await _db();
    final me = _as('u1', 'Gokul', db);
    await _settle();
    final now = DateTime.now();
    await me.saveTodo(_todo('Tomorrow task', now.add(const Duration(days: 1))));
    await me.saveTodo(_todo('Yesterday task', now.subtract(const Duration(days: 1))));
    await me.saveTodo(_todo('Later today', DateTime(now.year, now.month, now.day, 23, 59)));
    await _settle();

    expect(me.todayPlan.map((t) => t.title), ['Yesterday task', 'Later today']);
    expect(me.overdueTodos.single.title, 'Yesterday task');

    // Ticking one off removes it from the plan.
    await me.setTodoDone(me.todayPlan.first.id, true);
    await _settle();
    expect(me.todayPlan.map((t) => t.title), ['Later today']);
    expect(me.openTodos.length, 2);

    await me.deleteTodo(me.todos.firstWhere((t) => t.title == 'Later today').id);
    await _settle();
    expect(me.todayPlan, isEmpty);
    me.dispose();
  });

  test('old shared reminders become the family owner\'s to-dos', () async {
    final db = await _db(oldReminders: true);

    // A member opening the app first does not take them.
    final brother = _as('u2', 'Brother', db);
    await _settle();
    expect(brother.todos, isEmpty);
    expect((await db.collection('families/fam1/reminders').get()).docs, hasLength(1));
    brother.dispose();

    final me = _as('u1', 'Gokul', db);
    await _settle();
    expect(me.todos.single.title, 'Pay phone bill');
    expect(me.todos.single.owner, 'u1');
    expect((await db.collection('families/fam1/reminders').get()).docs, isEmpty);
    me.dispose();
  });

  testWidgets('add a to-do from the To-do screen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    late AppModel me;
    await tester.runAsync(() async {
      me = _as('u1', 'Gokul', await _db());
      await _settle();
    });
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(ColorScheme.fromSeed(seedColor: kBrandSeed)),
      home: ChangeNotifierProvider<AppModel>.value(
          value: me, child: const TodoScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Plan your day'), findsOneWidget);

    await tester.tap(find.text('New to-do'));
    await tester.pumpAndSettle();
    expect(find.text('What do you need to do?'), findsOneWidget);
    expect(find.text('Today'), findsWidgets);
    expect(find.text('Tomorrow'), findsOneWidget);
    expect(find.text('Remind me at'), findsOneWidget);

    // Empty title is caught in the sheet.
    final add = find.widgetWithText(FilledButton, 'Add to-do');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('Type what you need to do'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('todoTitle')), 'Buy groceries');
    await tester.tap(find.text('Tomorrow'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.runAsync(_settle);
    await tester.pumpAndSettle();

    final t = me.todos.single;
    expect(t.title, 'Buy groceries');
    expect(t.owner, 'u1');
    expect(t.date, ymd(DateTime.now().add(const Duration(days: 1))));
    expect(find.text('Buy groceries'), findsOneWidget);
    expect(find.text('Tomorrow'), findsOneWidget); // day heading
    expect(tester.takeException(), isNull);
    me.dispose();
  });
}
