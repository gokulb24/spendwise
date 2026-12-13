import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../data/constants.dart';
import '../models/debt.dart';
import '../models/expense.dart';
import '../models/family.dart';
import '../models/family_extras.dart';
import '../models/fund_use.dart';
import '../models/goal.dart';
import '../models/investment.dart';
import '../models/payout.dart';
import '../models/recurring.dart';
import '../models/todo.dart';
import '../services/notification_service.dart';
import '../utils/alert_plan.dart';
import '../utils/family_logic.dart';
import '../utils/format.dart';
import '../utils/insurance_import.dart';
import '../utils/summary.dart';

enum AppStage { loading, signedOut, needFamily, ready, loadError }

/// Single source of truth: Firebase auth + live Firestore family data + UI state.
/// The data model is identical to the web app, so both share one Firestore.
class AppModel extends ChangeNotifier {
  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  AppStage stage = AppStage.loading;
  User? user;
  Family? family;
  String currentMonth = ym(DateTime.now());

  // Live family data.
  List<Expense> expenses = [];
  Map<String, Map<String, double>> incomeByMonth = {};
  Map<String, Map<String, double>> budgetsByMonth = {};
  Map<String, double> totalOverrideByMonth = {};
  List<Goal> goals = [];
  List<Recurring> recurring = [];
  List<Debt> debts = [];
  List<Investment> investments = [];
  List<Todo> todos = []; // the signed-in user's own to-dos
  List<Payout> payouts = [];
  List<FundUse> fundUses = [];
  List<ShoppingItem> shopping = [];
  List<FamilyEvent> events = [];
  List<Policy> policies = [];
  List<FamilyDate> familyDates = [];
  List<Settlement> settlements = [];

  /// Monthly spending limit per tracked person (name -> amount).
  Map<String, double> allowances = {};
  Timer? _alertTimer;
  bool fromCache = false; // true when showing offline-cached data
  bool _recurringRan = false; // generate due recurring entries once per session

  final List<StreamSubscription> _subs = [];
  StreamSubscription<User?>? _authSub;

  AppModel({FirebaseAuth? auth, FirebaseFirestore? db})
      : _auth = auth ?? FirebaseAuth.instance,
        _db = db ?? FirebaseFirestore.instance {
    _authSub = _auth.authStateChanges().listen(_onAuth);
  }

  List<String> get members =>
      (family?.memberNames.isNotEmpty ?? false) ? family!.memberNames : const [];

  /// The family's category list, falling back to the built-in defaults.
  List<String> get categories =>
      (family?.categories.isNotEmpty ?? false) ? family!.categories : kCategories;

  Future<void> setCategories(List<String> cats) =>
      _familyDoc.update({'categories': cats});

  Future<void> addCategory(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || categories.contains(trimmed)) return Future.value();
    return setCategories([...categories, trimmed]);
  }

  Future<void> removeCategory(String name) =>
      setCategories(categories.where((c) => c != name).toList());

  // ---- auth ---------------------------------------------------------------
  Future<void> _onAuth(User? u) async {
    user = u;
    _cancelDataSubs();
    if (u == null) {
      family = null;
      _clearData();
      stage = AppStage.signedOut;
      notifyListeners();
      return;
    }
    // Find which family this user belongs to. Try the server; on a network
    // hiccup fall back to whatever is cached on-device. We only ever send an
    // existing member to the "create/join family" screen when we have DEFINITELY
    // read their profile and it has no family — otherwise a transient offline
    // read could make them create a duplicate family.
    DocumentSnapshot<Map<String, dynamic>>? udoc;
    try {
      udoc = await _db.collection('users').doc(u.uid).get();
    } catch (_) {
      try {
        udoc = await _db
            .collection('users')
            .doc(u.uid)
            .get(const GetOptions(source: Source.cache));
      } catch (_) {
        udoc = null;
      }
    }
    final fid = udoc?.data()?['familyId'] as String?;
    if (fid != null && fid.isNotEmpty) {
      _enterFamily(fid);
    } else if (udoc != null) {
      // Read SUCCEEDED (profile may be brand-new/absent) but there's no family
      // yet → genuinely needs to create or join one.
      stage = AppStage.needFamily;
      notifyListeners();
    } else {
      // Read genuinely FAILED (offline with no cache, or an error). Don't risk
      // a duplicate family — show a retryable error instead of "create family".
      stage = AppStage.loadError;
      notifyListeners();
    }
  }

  /// Re-attempt loading the signed-in user's family (used by the error screen).
  Future<void> retry() async {
    stage = AppStage.loading;
    notifyListeners();
    await _onAuth(_auth.currentUser);
  }

  Future<void> signIn(String email, String password) =>
      _auth.signInWithEmailAndPassword(email: email, password: password);

  Future<void> signUp(String name, String email, String password) async {
    final cred = await _auth.createUserWithEmailAndPassword(
        email: email, password: password);
    await cred.user?.updateDisplayName(name);
    await _db.collection('users').doc(cred.user!.uid).set(
        {'name': name, 'email': email}, SetOptions(merge: true));
    // authStateChanges already fired; refresh so displayName is present.
    user = _auth.currentUser;
  }

  Future<void> sendReset(String email) =>
      _auth.sendPasswordResetEmail(email: email);

  /// Sign in (or sign up, on first use) with a Google account.
  Future<void> signInWithGoogle() async {
    // In a browser, Firebase's own Google pop-up does the whole sign-in.
    if (kIsWeb) {
      final cred = await _auth.signInWithPopup(GoogleAuthProvider());
      final u = cred.user!;
      await _db.collection('users').doc(u.uid).set(
          {'name': u.displayName ?? '', 'email': u.email ?? ''},
          SetOptions(merge: true));
      user = _auth.currentUser;
      return;
    }
    final account = await GoogleSignIn.instance.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw FirebaseAuthException(
          code: 'no-google-id-token',
          message: 'Could not get Google credentials. '
              'Check that the SHA-1 fingerprint and Google sign-in are set up.');
    }
    final credential = GoogleAuthProvider.credential(idToken: idToken);
    final cred = await _auth.signInWithCredential(credential);
    final u = cred.user!;
    await _db.collection('users').doc(u.uid).set(
        {'name': u.displayName ?? '', 'email': u.email ?? ''},
        SetOptions(merge: true));
    user = _auth.currentUser;
  }

  Future<void> signOut() async {
    _cancelDataSubs();
    _clearData();
    family = null;
    try {
      if (!kIsWeb) await GoogleSignIn.instance.signOut();
    } catch (_) {
      // not signed in with Google — fine to ignore
    }
    await _auth.signOut();
  }

  // ---- family create / join ----------------------------------------------
  Future<void> createFamily(String name, List<String> memberNames) async {
    final uid = user!.uid;
    // Guard: if this user already belongs to a family, enter it instead of
    // creating a duplicate (belt-and-braces against the old offline bug).
    try {
      final existing = await _db.collection('users').doc(uid).get();
      final existingFid = existing.data()?['familyId'] as String?;
      if (existingFid != null && existingFid.isNotEmpty) {
        _enterFamily(existingFid);
        return;
      }
    } catch (_) {
      // Couldn't verify — proceed to create (rare now that _onAuth guards this).
    }
    final code = generateInviteCode();
    final ref = _db.collection('families').doc();
    await ref.set({
      'name': name,
      'ownerUid': uid,
      'inviteCode': code,
      'memberNames': memberNames,
      'members': {
        uid: {'name': user!.displayName ?? '', 'email': user!.email ?? ''}
      },
      'createdAt': FieldValue.serverTimestamp(),
    });
    // Public lookup so others can join by code without being able to read/list
    // every family. Holds only the family id — no names or emails.
    await _db.collection('invites').doc(code).set({'familyId': ref.id});
    await ref.collection('settings').doc('config').set({
      'incomeByMonth': {},
      'budgetsByMonth': {},
      'totalOverrideByMonth': {},
    });
    await _db.collection('users').doc(uid).set(
        {'familyId': ref.id, 'name': user!.displayName ?? '', 'email': user!.email ?? ''},
        SetOptions(merge: true));
    _enterFamily(ref.id);
  }

  /// Returns null on success, or a human-readable error.
  Future<String?> joinFamily(String code) async {
    final uid = user!.uid;
    final normalized = code.trim().toUpperCase();
    final invite = await _db.collection('invites').doc(normalized).get();
    final fid = invite.data()?['familyId'] as String?;
    if (!invite.exists || fid == null || fid.isEmpty) {
      return 'No family found with that code.';
    }
    try {
      // Merge ourselves into the members map. Using set(merge:true) with a
      // nested map (rather than a 'members.$uid' field path) is robust for any
      // Firebase UID, including ones that start with a digit.
      // The security rules only allow a non-member to add themselves when the
      // entry carries the family's CURRENT invite code.
      await _db.collection('families').doc(fid).set({
        'members': {
          uid: {
            'name': user!.displayName ?? '',
            'email': user!.email ?? '',
            'inviteCode': normalized,
          }
        }
      }, SetOptions(merge: true));
    } catch (_) {
      return 'Could not join that family — please check the code and try again.';
    }
    await _db.collection('users').doc(uid).set(
        {'familyId': fid, 'name': user!.displayName ?? '', 'email': user!.email ?? ''},
        SetOptions(merge: true));
    _enterFamily(fid);
    return null;
  }

  Future<void> updateFamily(String name, List<String> memberNames) =>
      _familyDoc.update({'name': name, 'memberNames': memberNames});

  /// True when the signed-in user created (owns) the current family.
  bool get isOwner =>
      family != null && user != null && family!.ownerUid == user!.uid;

  /// App users with access to the family: uid -> display label.
  Map<String, String> get accessList {
    final out = <String, String>{};
    family?.members.forEach((uid, v) {
      final m = v is Map ? v : const {};
      final name = (m['name'] ?? '').toString().trim();
      final email = (m['email'] ?? '').toString().trim();
      out[uid] = name.isNotEmpty ? name : (email.isNotEmpty ? email : 'Member');
    });
    return out;
  }

  /// Owner only: issue a new invite code and retire the old one, so anyone
  /// holding the old code can no longer join. Returns the new code.
  Future<String> regenerateInviteCode() async {
    if (!isOwner) throw StateError('Only the family owner can do this.');
    final oldCode = family!.inviteCode;
    final code = generateInviteCode();
    // Order matters for the rules: the family must carry the new code before
    // the matching invites/{code} lookup can be published.
    await _familyDoc.update({'inviteCode': code});
    await _db.collection('invites').doc(code).set({'familyId': family!.id});
    if (oldCode.isNotEmpty) {
      try {
        await _db.collection('invites').doc(oldCode).delete();
      } catch (_) {
        // Old lookup may never have existed (e.g. web-created family).
      }
    }
    return code;
  }

  /// Owner only: remove someone's access to the family.
  Future<void> removeAccess(String memberUid) {
    if (!isOwner) throw StateError('Only the family owner can do this.');
    if (memberUid == user!.uid) {
      throw StateError('The owner cannot remove themselves.');
    }
    return _familyDoc
        .update({FieldPath(['members', memberUid]): FieldValue.delete()});
  }

  /// Called when the family can no longer be read (removed from it, or it was
  /// deleted): forget it locally and send the user to create/join a family.
  Future<void> _lostFamilyAccess() async {
    _cancelDataSubs();
    _clearData();
    family = null;
    final uid = user?.uid;
    if (uid != null) {
      try {
        await _db.collection('users').doc(uid).set(
            {'familyId': FieldValue.delete()}, SetOptions(merge: true));
      } catch (_) {}
    }
    stage = AppStage.needFamily;
    notifyListeners();
  }

  DocumentReference<Map<String, dynamic>> get _familyDoc =>
      _db.collection('families').doc(family!.id);

  // ---- live listeners -----------------------------------------------------
  void _enterFamily(String fid) {
    _cancelDataSubs();
    _clearData();
    stage = AppStage.ready;
    final fref = _db.collection('families').doc(fid);

    _subs.add(fref.snapshots().listen((doc) {
      final d = doc.data();
      if (d == null) return;
      family = Family.fromMap(fid, d);
      notifyListeners();
    }, onError: (Object e) {
      // Removed from the family (or it was deleted): the rules now deny reads.
      if (e is FirebaseException && e.code == 'permission-denied') {
        _lostFamilyAccess();
      }
    }));

    _subs.add(
        fref.collection('settings').doc('config').snapshots().listen((doc) {
      final d = doc.data() ?? {};
      incomeByMonth = _numMapMap(d['incomeByMonth']);
      budgetsByMonth = _numMapMap(d['budgetsByMonth']);
      totalOverrideByMonth = _numMap(d['totalOverrideByMonth']);
      allowances = _numMap(d['allowances']);
      notifyListeners();
      _checkBudgetAlerts();
    }));

    _subs.add(fref.collection('expenses').snapshots().listen((snap) {
      expenses = snap.docs
          .map((d) => Expense.fromMap(d.id, d.data()))
          .toList();
      fromCache = snap.metadata.isFromCache;
      notifyListeners();
      _checkBudgetAlerts();
    }));

    _subs.add(fref.collection('goals').snapshots().listen((snap) {
      goals = snap.docs.map((d) => Goal.fromMap(d.id, d.data())).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      notifyListeners();
    }));

    _subs.add(fref.collection('recurring').snapshots().listen((snap) {
      recurring =
          snap.docs.map((d) => Recurring.fromMap(d.id, d.data())).toList();
      notifyListeners();
      _generateDueRecurring(); // create any expenses that are now due
      _scheduleAlertsSoon();
    }));

    _subs.add(fref.collection('debts').snapshots().listen((snap) {
      debts = snap.docs.map((d) => Debt.fromMap(d.id, d.data())).toList()
        ..sort((a, b) => b.outstanding.compareTo(a.outstanding));
      notifyListeners();
      _scheduleAlertsSoon();
    }));

    _subs.add(fref.collection('investments').snapshots().listen((snap) {
      investments =
          snap.docs.map((d) => Investment.fromMap(d.id, d.data())).toList()
            ..sort((a, b) => b.currentValue.compareTo(a.currentValue));
      notifyListeners();
    }));

    _subs.add(fref.collection('payouts').snapshots().listen((snap) {
      payouts = snap.docs.map((d) => Payout.fromMap(d.id, d.data())).toList()
        ..sort(_comparePayouts);
      notifyListeners();
    }));

    _subs.add(fref.collection('fundUses').snapshots().listen((snap) {
      fundUses = snap.docs.map((d) => FundUse.fromMap(d.id, d.data())).toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      notifyListeners();
    }));

    // To-dos are private: load only this user's own (the rules enforce it).
    final uid = user?.uid ?? '';
    _subs.add(fref
        .collection('todos')
        .where('owner', isEqualTo: uid)
        .snapshots()
        .listen((snap) {
      todos = snap.docs.map((d) => Todo.fromMap(d.id, d.data())).toList()
        ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
      notifyListeners();
      // Keep this phone's notifications in sync with *my* open to-dos only.
      _scheduleAlertsSoon();
    }));

    _subs.add(fref.collection('shopping').snapshots().listen((snap) {
      shopping = snap.docs
          .map((d) => ShoppingItem.fromMap(d.id, d.data()))
          .toList()
        ..sort((a, b) => a.done != b.done
            ? (a.done ? 1 : -1)
            : b.at.compareTo(a.at));
      notifyListeners();
    }));

    _subs.add(fref.collection('events').snapshots().listen((snap) {
      events = snap.docs.map((d) => FamilyEvent.fromMap(d.id, d.data())).toList()
        ..sort((a, b) => a.closed != b.closed
            ? (a.closed ? 1 : -1)
            : b.start.compareTo(a.start));
      notifyListeners();
    }));

    _subs.add(fref.collection('policies').snapshots().listen((snap) {
      policies = snap.docs.map((d) => Policy.fromMap(d.id, d.data())).toList()
        ..sort((a, b) => a.nextDue.compareTo(b.nextDue));
      notifyListeners();
      _scheduleAlertsSoon();
    }));

    // Dates to remember are private: load only this user's own.
    _subs.add(fref
        .collection('dates')
        .where('owner', isEqualTo: user?.uid ?? '')
        .snapshots()
        .listen((snap) {
      familyDates =
          snap.docs.map((d) => FamilyDate.fromMap(d.id, d.data())).toList();
      final now = DateTime.now();
      familyDates.sort(
          (a, b) => nextOccurrence(a, now).compareTo(nextOccurrence(b, now)));
      notifyListeners();
      _scheduleAlertsSoon();
    }));

    _subs.add(fref.collection('settlements').snapshots().listen((snap) {
      settlements = snap.docs
          .map((d) => Settlement.fromMap(d.id, d.data()))
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      notifyListeners();
    }));
    _adoptOldReminders(fref, uid);
    _adoptSharedDates(fref, uid);

    notifyListeners();
  }

  // ---- expense CRUD -------------------------------------------------------
  Future<void> addExpense(Expense e) {
    if (ymStr(e.date) != currentMonth) currentMonth = ymStr(e.date);
    return _familyDoc.collection('expenses').add({
      ...e.toMap(),
      'by': user?.uid,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> updateExpense(String id, Expense e) =>
      _familyDoc.collection('expenses').doc(id).update(e.toMap());

  Future<void> deleteExpense(String id) =>
      _familyDoc.collection('expenses').doc(id).delete();

  /// Delete an expense and return an "undo" that puts it back exactly as it
  /// was (same id, who added it, when), for the Undo button after a swipe.
  Future<Future<void> Function()> deleteExpenseWithUndo(String id) async {
    final ref = _familyDoc.collection('expenses').doc(id);
    Map<String, dynamic>? saved;
    try {
      final data = (await ref.get()).data();
      // Copy: some backends hand back a live map that the delete clears.
      if (data != null) saved = Map<String, dynamic>.of(data);
    } catch (_) {}
    // Fall back to what the app already holds if the read failed.
    saved ??= () {
      for (final e in expenses) {
        if (e.id == id) return {...e.toMap(), if (e.by != null) 'by': e.by};
      }
      return null;
    }();
    await ref.delete();
    final restore = saved;
    return () async {
      if (restore != null) await ref.set(restore);
    };
  }

  /// Possible duplicate: same amount, category and date already exists.
  Expense? findPossibleDuplicate(Expense e) {
    for (final x in expenses) {
      if (x.id != e.id &&
          x.amt == e.amt &&
          x.cat == e.cat &&
          x.date == e.date) {
        return x;
      }
    }
    return null;
  }

  // ---- goals --------------------------------------------------------------
  Future<void> saveGoal(Goal g) {
    final col = _familyDoc.collection('goals');
    return g.id.isEmpty ? col.add(g.toMap()) : col.doc(g.id).set(g.toMap());
  }

  Future<void> contributeToGoal(String id, double amount) =>
      _familyDoc.collection('goals').doc(id).update(
          {'saved': FieldValue.increment(amount)});

  Future<void> deleteGoal(String id) =>
      _familyDoc.collection('goals').doc(id).delete();

  // ---- recurring ----------------------------------------------------------
  Future<void> saveRecurring(Recurring r) {
    final col = _familyDoc.collection('recurring');
    return r.id.isEmpty ? col.add(r.toMap()) : col.doc(r.id).set(r.toMap());
  }

  Future<void> setRecurringActive(String id, bool active) =>
      _familyDoc.collection('recurring').doc(id).update({'active': active});

  Future<void> deleteRecurring(String id) =>
      _familyDoc.collection('recurring').doc(id).delete();

  // ---- debts --------------------------------------------------------------
  double get totalOutstanding =>
      debts.fold(0.0, (s, d) => s + (d.closed ? 0 : d.outstanding));

  Future<void> saveDebt(Debt d) {
    final col = _familyDoc.collection('debts');
    return d.id.isEmpty ? col.add(d.toMap()) : col.doc(d.id).set(d.toMap());
  }

  Future<void> deleteDebt(String id) =>
      _familyDoc.collection('debts').doc(id).delete();

  Future<void> setDebtClosed(String id, bool closed) =>
      _familyDoc.collection('debts').doc(id).update({'closed': closed});

  Future<void> addDebtPayment(String id, DebtPayment p) {
    final debt = debts.firstWhere((d) => d.id == id);
    final list = [...debt.payments, p]
      ..sort((a, b) => b.date.compareTo(a.date));
    return _familyDoc
        .collection('debts')
        .doc(id)
        .update({'payments': list.map((e) => e.toMap()).toList()});
  }

  /// Tag (or untag) an existing repayment as paid from the insurance fund.
  Future<void> setDebtPaymentFromFund(String id, int index, bool fromFund) {
    final debt = debts.firstWhere((d) => d.id == id);
    final list = [...debt.payments];
    final p = list[index];
    final note = fromFund
        ? (p.note.isEmpty ? 'From insurance fund' : p.note)
        : (p.note == 'From insurance fund' ? '' : p.note);
    list[index] = DebtPayment(
        date: p.date, amount: p.amount, note: note, fromFund: fromFund);
    return _familyDoc
        .collection('debts')
        .doc(id)
        .update({'payments': list.map((e) => e.toMap()).toList()});
  }

  Future<void> removeDebtPayment(String id, int index) {
    final debt = debts.firstWhere((d) => d.id == id);
    final list = [...debt.payments]..removeAt(index);
    return _familyDoc
        .collection('debts')
        .doc(id)
        .update({'payments': list.map((e) => e.toMap()).toList()});
  }

  // ---- insurance fund -----------------------------------------------------
  // Payouts (insurance claims, arrears, settlements) feed a fund. Money
  // allocated from the fund is recorded on the real SpendWise debts (payments
  // tagged `fromFund`) and goals (`fundSaved`), so balances stay consistent.

  /// Received first, then in progress, then pending; biggest first within.
  static int _comparePayouts(Payout a, Payout b) {
    final s = a.status.index.compareTo(b.status.index);
    return s != 0 ? s : b.amount.compareTo(a.amount);
  }

  double get fundTotal => payouts.fold(0.0, (s, p) => s + p.amount);
  double get fundReceived =>
      payouts.where((p) => p.isReceived).fold(0.0, (s, p) => s + p.amount);
  double get fundToReceive => fundTotal - fundReceived;
  double get fundToDebts => debts.fold(0.0, (s, d) => s + d.paidFromFund);
  double get fundToGoals => goals.fold(0.0, (s, g) => s + g.fundSaved);
  /// Bought outright from the fund (bike, phone, …).
  double get fundSpent => fundUses
      .where((u) => !u.isLend)
      .fold(0.0, (s, u) => s + u.amount);

  /// Given to people and not paid back yet. Money they return goes back
  /// into available cash.
  double get fundLentOut =>
      fundUses.where((u) => u.isLend).fold(0.0, (s, u) => s + u.stillOut);

  double get fundAllocated =>
      fundToDebts + fundToGoals + fundSpent + fundLentOut;

  /// Cash actually received that hasn't been allocated yet (can go negative).
  double get fundAvailable => fundReceived - fundAllocated;

  /// All payouts (received or not) not yet allocated.
  double get fundUnallocated => fundTotal - fundAllocated;

  Future<void> savePayout(Payout p) {
    final col = _familyDoc.collection('payouts');
    return p.id.isEmpty ? col.add(p.toMap()) : col.doc(p.id).set(p.toMap());
  }

  Future<void> saveFundUse(FundUse u) {
    final col = _familyDoc.collection('fundUses');
    return u.id.isEmpty ? col.add(u.toMap()) : col.doc(u.id).set(u.toMap());
  }

  Future<void> deleteFundUse(String id) =>
      _familyDoc.collection('fundUses').doc(id).delete();

  /// Record money a person paid back (never more than they owe).
  Future<void> recordFundReturn(String id, double amount) {
    final u = fundUses.firstWhere((x) => x.id == id);
    final total = (u.returned + amount).clamp(0, u.amount).toDouble();
    return _familyDoc.collection('fundUses').doc(id).update({'returned': total});
  }

  Future<void> deletePayout(String id) =>
      _familyDoc.collection('payouts').doc(id).delete();

  Future<void> setPayoutStatus(String id, PayoutStatus s) => _familyDoc
      .collection('payouts')
      .doc(id)
      .update({'status': s.name, if (s == PayoutStatus.received) 'date': todayIso()});

  /// Pay toward a debt out of the insurance fund.
  Future<void> allocateToDebt(String debtId, double amount, String date,
          {String note = ''}) =>
      addDebtPayment(
          debtId,
          DebtPayment(
              date: date,
              amount: amount,
              note: note.isEmpty ? 'From insurance fund' : note,
              fromFund: true));

  /// Set money aside for a goal out of the insurance fund.
  Future<void> allocateToGoal(String goalId, double amount) =>
      _familyDoc.collection('goals').doc(goalId).update({
        'saved': FieldValue.increment(amount),
        'fundSaved': FieldValue.increment(amount),
      });

  /// Create a new savings goal funded straight from the insurance fund.
  Future<void> createGoalFromFund(
          String name, double target, double amount) =>
      _familyDoc.collection('goals').add(Goal(
            id: '',
            name: name,
            type: 'savings',
            target: target,
            saved: amount,
            fundSaved: amount,
          ).toMap());

  /// Undo part of a goal's fund allocation (never below zero).
  Future<void> unallocateFromGoal(String goalId, double amount) {
    final g = goals.firstWhere((x) => x.id == goalId);
    final take = amount.clamp(0, g.fundSaved).toDouble();
    return _familyDoc.collection('goals').doc(goalId).update({
      'saved': FieldValue.increment(-take),
      'fundSaved': FieldValue.increment(-take),
    });
  }

  /// Merge an Insurance Fund backup into this family. Safe to run again:
  /// payouts, debts and goals are matched by name, and debt payments already
  /// present (same date + amount + fund tag) are skipped.
  /// Returns a short summary for the user.
  Future<String> importInsuranceFund(InsuranceImport data) async {
    String key(String s) => s.trim().toLowerCase();
    var addedPayouts = 0, updatedPayouts = 0, newDebts = 0, newPayments = 0;
    var newGoals = 0;

    // Payouts: update the one with the same name, else add.
    final byName = {for (final p in payouts) key(p.name): p};
    final batch = _db.batch();
    final payCol = _familyDoc.collection('payouts');
    for (final p in data.payouts) {
      final existing = byName[key(p.name)];
      if (existing != null) {
        batch.set(payCol.doc(existing.id), p.toMap());
        updatedPayouts++;
      } else {
        batch.set(payCol.doc(), p.toMap());
        addedPayouts++;
      }
    }

    // Debts: add the fund payments to the matching SpendWise debt, else create.
    final debtCol = _familyDoc.collection('debts');
    final debtsByName = {for (final d in debts) key(d.name): d};
    for (final d in data.debts) {
      final existing = debtsByName[key(d.name)];
      if (existing == null) {
        batch.set(
            debtCol.doc(),
            Debt(
              id: '',
              name: d.name,
              type: d.type,
              principal: d.principal,
              rate: d.rate,
              emi: 0,
              startDate: '', // the backup doesn't record when a loan was taken
              payments: [...d.payments]
                ..sort((a, b) => b.date.compareTo(a.date)),
              closed: false,
            ).toMap());
        newDebts++;
        newPayments += d.payments.length;
      } else {
        bool same(DebtPayment a, DebtPayment b) =>
            a.date == b.date && a.amount == b.amount && a.fromFund == b.fromFund;
        // Count duplicates so repeated identical payments are kept as many
        // times as the backup has them.
        final have = [...existing.payments];
        final toAdd = <DebtPayment>[];
        for (final p in d.payments) {
          final i = have.indexWhere((h) => same(h, p));
          if (i >= 0) {
            have.removeAt(i);
          } else {
            toAdd.add(p);
          }
        }
        if (toAdd.isNotEmpty) {
          final list = [...existing.payments, ...toAdd]
            ..sort((a, b) => b.date.compareTo(a.date));
          batch.update(debtCol.doc(existing.id),
              {'payments': list.map((e) => e.toMap()).toList()});
          newPayments += toAdd.length;
        }
      }
    }

    // Goals: create, or top up the fund share of a matching goal.
    final goalCol = _familyDoc.collection('goals');
    final goalsByName = {for (final g in goals) key(g.name): g};
    for (final g in data.goals) {
      final existing = goalsByName[key(g.name)];
      if (existing == null) {
        batch.set(
            goalCol.doc(),
            Goal(
                    id: '',
                    name: g.name,
                    type: 'savings',
                    target: g.target,
                    saved: g.funded,
                    fundSaved: g.funded)
                .toMap());
        newGoals++;
      } else if (g.funded > existing.fundSaved) {
        final extra = g.funded - existing.fundSaved;
        batch.update(goalCol.doc(existing.id), {
          'saved': FieldValue.increment(extra),
          'fundSaved': FieldValue.increment(extra),
        });
      }
    }

    await batch.commit();
    final parts = <String>[
      if (addedPayouts > 0) '$addedPayouts payouts added',
      if (updatedPayouts > 0) '$updatedPayouts payouts updated',
      if (newDebts > 0) '$newDebts loans added',
      if (newPayments > 0) '$newPayments repayments recorded',
      if (newGoals > 0) '$newGoals goals added',
    ];
    return parts.isEmpty ? 'Everything was already up to date.' : parts.join(' · ');
  }

  // ---- investments --------------------------------------------------------
  double get totalInvested => investments.fold(0.0, (s, i) => s + i.invested);
  double get totalPortfolioValue =>
      investments.fold(0.0, (s, i) => s + i.currentValue);
  double get totalReturns => totalPortfolioValue - totalInvested;

  Future<void> saveInvestment(Investment inv) {
    final col = _familyDoc.collection('investments');
    return inv.id.isEmpty ? col.add(inv.toMap()) : col.doc(inv.id).set(inv.toMap());
  }

  Future<void> deleteInvestment(String id) =>
      _familyDoc.collection('investments').doc(id).delete();

  // ---- to-do (day plan) ---------------------------------------------------
  // Private per person. Each open to-do fires a notification at its time.

  List<Todo> get openTodos => todos.where((t) => !t.done).toList();
  List<Todo> get overdueTodos => todos.where((t) => t.isOverdue).toList();

  /// Today's plan: anything overdue plus everything still open for today,
  /// in time order.
  List<Todo> get todayPlan {
    final today = todayIso();
    return todos
        .where((t) => !t.done && (t.date == today || t.isOverdue))
        .toList()
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
  }

  Future<void> saveTodo(Todo t) {
    final col = _familyDoc.collection('todos');
    final data = Todo(
      id: t.id,
      owner: user?.uid ?? t.owner,
      title: t.title,
      note: t.note,
      date: t.date,
      hour: t.hour,
      minute: t.minute,
      done: t.done,
    ).toMap();
    return t.id.isEmpty ? col.add(data) : col.doc(t.id).set(data);
  }

  Future<void> setTodoDone(String id, bool done) =>
      _familyDoc.collection('todos').doc(id).update({'done': done});

  Future<void> deleteTodo(String id) =>
      _familyDoc.collection('todos').doc(id).delete();

  /// Reminders (before To-do) were shared by the whole family. The family
  /// owner adopts any that are left as their own to-dos, once, so nothing is
  /// lost and other members stop being notified about them.
  Future<void> _adoptOldReminders(
      DocumentReference<Map<String, dynamic>> fref, String uid) async {
    if (uid.isEmpty) return;
    try {
      // Read the owner straight from the family doc: the in-memory family
      // may not have loaded yet when this runs.
      final fam = await fref.get();
      if (fam.data()?['ownerUid'] != uid) return;
      final old = await fref.collection('reminders').get();
      for (final d in old.docs) {
        final r = d.data();
        await fref.collection('todos').doc(d.id).set({
          'owner': uid,
          'title': r['title'] ?? '',
          'note': r['note'] ?? '',
          'date': r['date'] ?? todayIso(),
          'hour': r['hour'] ?? 9,
          'minute': r['minute'] ?? 0,
          'done': r['done'] ?? false,
        });
        await d.reference.delete();
      }
    } catch (_) {
      // Offline or not allowed: try again next time the app opens.
    }
  }

  // ---- family: who's who --------------------------------------------------

  /// View-only member (kids, elderly parents): can see but not change family
  /// money data. They can still use their own to-dos and the shopping list.
  bool get isViewer =>
      family != null && user != null && family!.viewers.contains(user!.uid);
  bool get canEdit => !isViewer;

  /// Display name for an app user's uid ("Amma"), or '' if unknown.
  String nameOfUid(String? uid) => family?.nameOf(uid) ?? '';

  /// Owner only: make an app user view-only or give back edit access.
  Future<void> setViewer(String uid, bool viewer) =>
      _familyDoc.update({
        'viewers': viewer
            ? FieldValue.arrayUnion([uid])
            : FieldValue.arrayRemove([uid]),
      });

  /// Latest expenses by when they were added (for the activity feed).
  /// Only expenses dated in the month picked on the Dashboard: an old
  /// expense added or edited today must not show up in this month's view.
  List<Expense> recentActivity(int limit) {
    final list = [...monthExpenses]..sort((a, b) {
        final x = (b.at ?? 0).compareTo(a.at ?? 0);
        return x != 0 ? x : b.date.compareTo(a.date);
      });
    return list.take(limit).toList();
  }

  // ---- shopping list (shared) ----------------------------------------------

  Future<void> addShoppingItem(String name, {String qty = ''}) =>
      _familyDoc.collection('shopping').add(ShoppingItem(
            id: '',
            name: name,
            qty: qty,
            addedBy: user?.uid ?? '',
            at: DateTime.now().millisecondsSinceEpoch,
          ).toMap());

  Future<void> setShoppingDone(String id, bool done) =>
      _familyDoc.collection('shopping').doc(id).update(
          {'done': done, 'doneBy': done ? (user?.uid ?? '') : ''});

  Future<void> deleteShoppingItem(String id) =>
      _familyDoc.collection('shopping').doc(id).delete();

  Future<void> clearBoughtItems() async {
    final batch = _db.batch();
    for (final i in shopping.where((i) => i.done)) {
      batch.delete(_familyDoc.collection('shopping').doc(i.id));
    }
    await batch.commit();
  }

  // ---- events (budgets that span months) ---------------------------------

  Future<void> saveEvent(FamilyEvent e) {
    final col = _familyDoc.collection('events');
    return e.id.isEmpty ? col.add(e.toMap()) : col.doc(e.id).set(e.toMap());
  }

  Future<void> deleteEvent(String id) =>
      _familyDoc.collection('events').doc(id).delete();

  List<Expense> expensesForEvent(String id) =>
      expenses.where((e) => e.event == id).toList()
        ..sort((a, b) => b.date.compareTo(a.date));

  double spentOnEvent(String id) =>
      expenses.where((e) => e.event == id).fold(0.0, (s, e) => s + e.amt);

  // ---- insurance policies --------------------------------------------------

  Future<void> savePolicy(Policy p) {
    final col = _familyDoc.collection('policies');
    return p.id.isEmpty ? col.add(p.toMap()) : col.doc(p.id).set(p.toMap());
  }

  Future<void> deletePolicy(String id) =>
      _familyDoc.collection('policies').doc(id).delete();

  /// Premium paid: move the due date on, and optionally record the expense.
  Future<void> markPremiumPaid(Policy p, {bool addAsExpense = true}) async {
    await _familyDoc
        .collection('policies')
        .doc(p.id)
        .update({'nextDue': advancePremium(p.nextDue, p.frequency)});
    if (addAsExpense && p.premium > 0) {
      await addExpense(Expense(
        id: '',
        date: todayIso(),
        desc: '${p.name} premium',
        cat: categories.contains('Insurance') ? 'Insurance' : categories.first,
        mem: members.contains(p.insured)
            ? p.insured
            : (members.isNotEmpty ? members.first : ''),
        amt: p.premium,
        pay: 'Bank Transfer',
      ));
    }
  }

  // ---- family dates (birthdays, anniversaries) -----------------------------

  Future<void> saveFamilyDate(FamilyDate d) {
    final col = _familyDoc.collection('dates');
    final data = FamilyDate(
      id: d.id,
      owner: user?.uid ?? d.owner, // always mine
      name: d.name,
      type: d.type,
      month: d.month,
      day: d.day,
      year: d.year,
    ).toMap();
    return d.id.isEmpty ? col.add(data) : col.doc(d.id).set(data);
  }

  Future<void> deleteFamilyDate(String id) =>
      _familyDoc.collection('dates').doc(id).delete();

  /// Dates were briefly shared by the whole family. The family owner takes
  /// any that have no owner yet, once, so nothing is lost.
  Future<void> _adoptSharedDates(
      DocumentReference<Map<String, dynamic>> fref, String uid) async {
    if (uid.isEmpty) return;
    try {
      final fam = await fref.get();
      if (fam.data()?['ownerUid'] != uid) return;
      final all = await fref.collection('dates').get();
      for (final d in all.docs) {
        if ((d.data()['owner'] ?? '').toString().isEmpty) {
          await d.reference.update({'owner': uid});
        }
      }
    } catch (_) {
      // Offline, or already private under the deployed rules: nothing to do.
    }
  }

  // ---- settle up -----------------------------------------------------------

  Map<String, double> get balances => settleBalances(expenses, settlements);

  List<({String from, String to, double amount})> get suggestedPayments =>
      suggestPayments(balances);

  Future<void> addSettlement(String from, String to, double amount) =>
      _familyDoc.collection('settlements').add(Settlement(
              id: '', from: from, to: to, amount: amount, date: todayIso())
          .toMap());

  Future<void> deleteSettlement(String id) =>
      _familyDoc.collection('settlements').doc(id).delete();

  // ---- coming up & alerts --------------------------------------------------

  /// Bills, EMIs, premiums and family dates in the next [days] days, soonest
  /// first (for the Dashboard's "Coming up" card).
  List<UpcomingItem> upcoming({int days = 7}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final end = today.add(Duration(days: days));
    bool inRange(DateTime d) => !d.isBefore(today) && !d.isAfter(end);
    final out = <UpcomingItem>[];
    for (final r in recurring.where((r) => r.active)) {
      final d = DateTime.tryParse(r.nextDate);
      if (d != null && inRange(d)) {
        out.add(UpcomingItem(d, r.desc, inr(r.amt), UpcomingKind.bill));
      }
    }
    for (final debt in debts) {
      final d = nextEmiDue(debt, now);
      if (d != null && inRange(d)) {
        out.add(UpcomingItem(d, '${debt.name} EMI', inr(debt.emi), UpcomingKind.emi));
      }
    }
    for (final p in policies) {
      final d = DateTime.tryParse(p.nextDue);
      // Overdue premiums stay listed until marked paid.
      if (d != null && !d.isAfter(end)) {
        out.add(UpcomingItem(d, '${p.name} premium',
            p.premium > 0 ? inr(p.premium) : p.insurer, UpcomingKind.premium));
      }
    }
    for (final f in familyDates) {
      final d = nextOccurrence(f, now);
      if (inRange(d)) {
        final years = f.year != null ? d.year - f.year! : null;
        out.add(UpcomingItem(
            d,
            f.name,
            years != null && years > 0
                ? (f.type == 'Birthday' ? 'Turns $years' : '$years years')
                : f.type,
            UpcomingKind.date));
      }
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  void _scheduleAlertsSoon() {
    _alertTimer?.cancel();
    _alertTimer = Timer(const Duration(milliseconds: 600), syncAlerts);
  }

  /// Rebuild every scheduled notification on this phone: my to-dos, plus
  /// family bills, EMIs, premiums and dates (if switched on in Settings).
  Future<void> syncAlerts() async {
    final now = DateTime.now();
    DateTime at(DateTime d, int h, [int m = 0]) =>
        DateTime(d.year, d.month, d.day, h, m);
    final alerts = <PlannedAlert>[
      for (final t in todos.where((t) => !t.done))
        PlannedAlert(
          key: 'todo:${t.id}',
          when: t.dateTime,
          title: t.title.isEmpty ? 'To-do' : t.title,
          body: t.note.isNotEmpty
              ? t.note
              : 'Time to do this. Tap to open your plan.',
          asAlarm: true,
        ),
    ];
    if (AlertPrefs.bills) {
      // Repeat every period on their own (see utils/alert_plan.dart).
      for (final r in recurring.where((r) => r.active)) {
        final d = DateTime.tryParse(r.nextDate);
        if (d == null) continue;
        alerts.addAll(billAlerts(
            key: 'bill:${r.id}',
            name: r.desc,
            detail: '${inr(r.amt)} · ${frequencyName(r.frequency).toLowerCase()} bill',
            frequency: r.frequency,
            next: d,
            anchorDay: r.anchorDay,
            now: now));
      }
      for (final debt in debts) {
        final d = nextEmiDue(debt, now);
        final start = DateTime.tryParse(debt.startDate);
        if (d == null || start == null) continue;
        alerts.addAll(billAlerts(
            key: 'emi:${debt.id}',
            name: '${debt.name} EMI',
            detail: '${inr(debt.emi)} monthly EMI',
            frequency: 'monthly',
            next: d,
            anchorDay: start.day,
            now: now));
      }
      for (final p in policies) {
        final d = DateTime.tryParse(p.nextDue);
        if (d == null) continue;
        for (final before in const [7, 1]) {
          alerts.add(PlannedAlert(
              key: 'premium:${p.id}:${p.nextDue}:$before',
              when: at(d.subtract(Duration(days: before)), 9),
              title: before == 1
                  ? '${p.name} premium due tomorrow'
                  : '${p.name} premium due in a week',
              body: [
                if (p.premium > 0) inr(p.premium),
                if (p.insurer.isNotEmpty) p.insurer,
                fmtDay(p.nextDue),
              ].join(' · ')));
        }
      }
    }
    if (AlertPrefs.dates) {
      // Every year, the evening before and the morning of.
      for (final f in familyDates) {
        alerts.addAll(familyDateAlerts(f, now));
      }
    }
    await NotificationService.rescheduleAll(alerts);
  }

  /// Budget and allowance alerts for THIS calendar month: notify once when a
  /// category (or a person's allowance) passes 80% and again at 100%.
  Future<void> _checkBudgetAlerts() async {
    if (!AlertPrefs.budgets || family == null) return;
    final month = ym(DateTime.now());
    final thisMonth = expenses.where((e) => ymStr(e.date) == month);
    final byCat = <String, double>{};
    final byMem = <String, double>{};
    for (final e in thisMonth) {
      byCat[e.cat] = (byCat[e.cat] ?? 0) + e.amt;
      byMem[e.mem] = (byMem[e.mem] ?? 0) + e.amt;
    }
    final budgets = budgetsByMonth[month] ?? const <String, double>{};
    for (final entry in budgets.entries) {
      final spent = byCat[entry.key] ?? 0;
      final level = budgetLevel(spent, entry.value);
      if (level == 0) continue;
      if (!await NotificationService.claimOnce('budget:$month:${entry.key}:$level')) {
        continue;
      }
      await NotificationService.showNow(
          'budget:$month:${entry.key}',
          level == 100
              ? '${entry.key}: budget used up'
              : '${entry.key}: ${((spent / entry.value) * 100).floor()}% of budget used',
          '${inr(spent)} of ${inr(entry.value)} this month');
    }
    for (final entry in allowances.entries) {
      final spent = byMem[entry.key] ?? 0;
      final level = budgetLevel(spent, entry.value);
      if (level == 0) continue;
      if (!await NotificationService.claimOnce('allow:$month:${entry.key}:$level')) {
        continue;
      }
      await NotificationService.showNow(
          'allow:$month:${entry.key}',
          level == 100
              ? '${entry.key} has used their allowance'
              : '${entry.key} has used ${((spent / entry.value) * 100).floor()}% of their allowance',
          '${inr(spent)} of ${inr(entry.value)} this month');
    }
  }

  /// Materialise any recurring occurrences whose date has arrived, up to today.
  /// Generated expenses use a deterministic id (`rec_{recurringId}_{date}`) so
  /// two devices generating the same occurrence can't create duplicates.
  Future<void> _generateDueRecurring() async {
    if (_recurringRan || family == null) return;
    _recurringRan = true;
    final today = todayIso();
    final expCol = _familyDoc.collection('expenses');
    for (final r in recurring) {
      if (!r.active) continue;
      var next = r.nextDate;
      var guard = 0;
      while (next.compareTo(today) <= 0 && guard++ < 200) {
        final compact = next.replaceAll('-', '');
        await expCol.doc('rec_${r.id}_$compact').set({
          'date': next,
          'desc': r.desc,
          'cat': r.cat,
          'mem': r.mem,
          'amt': r.amt,
          'pay': r.pay,
          'tags': const ['recurring'],
          'note': '',
          'by': user?.uid,
          'at': DateTime.now().millisecondsSinceEpoch,
        });
        next = Recurring.advance(next, r.frequency, anchorDay: r.anchorDay);
      }
      if (next != r.nextDate) {
        await _familyDoc
            .collection('recurring')
            .doc(r.id)
            .update({'nextDate': next});
      }
    }
  }

  @visibleForTesting
  Future<void> reRunRecurringForTest() async {
    _recurringRan = false;
    await _generateDueRecurring();
  }

  // ---- budgets / income / override ---------------------------------------
  void _ensureMonth(String m) {
    budgetsByMonth[m] ??= Map<String, double>.from(kDefaultBudgets);
    final inc = incomeByMonth[m] ?? {};
    for (final mb in members) {
      inc[mb] ??= 0;
    }
    incomeByMonth[m] = inc;
  }

  Future<void> _saveSettings() => _familyDoc.collection('settings').doc('config').set({
        'incomeByMonth': incomeByMonth,
        'budgetsByMonth': budgetsByMonth,
        'totalOverrideByMonth': totalOverrideByMonth,
      }, SetOptions(merge: true));

  /// Monthly limit for a tracked person; 0 removes it.
  Future<void> setAllowance(String member, double value) {
    if (value <= 0) {
      allowances.remove(member);
    } else {
      allowances[member] = value;
    }
    notifyListeners();
    // mergeFields replaces the whole map, so a removed person really goes
    // (a plain merge would keep their old value).
    return _familyDoc.collection('settings').doc('config').set(
        {'allowances': allowances}, SetOptions(mergeFields: ['allowances']));
  }

  Future<void> setBudget(String cat, double value) {
    _ensureMonth(currentMonth);
    budgetsByMonth[currentMonth]![cat] = value;
    notifyListeners();
    return _saveSettings();
  }

  Future<void> setIncome(String member, double value) {
    _ensureMonth(currentMonth);
    incomeByMonth[currentMonth]![member] = value;
    notifyListeners();
    return _saveSettings();
  }

  Future<void> setTotalOverride(double? value) {
    if (value == null) {
      totalOverrideByMonth.remove(currentMonth);
    } else {
      totalOverrideByMonth[currentMonth] = value;
    }
    notifyListeners();
    return _saveSettings();
  }

  // ---- derived / helpers --------------------------------------------------
  void setMonth(String m) {
    currentMonth = m;
    notifyListeners();
  }

  Map<String, double> get currentBudgets {
    _ensureMonth(currentMonth);
    return budgetsByMonth[currentMonth]!;
  }

  Map<String, double> get currentIncome {
    _ensureMonth(currentMonth);
    return incomeByMonth[currentMonth]!;
  }

  double? get currentOverride => totalOverrideByMonth[currentMonth];

  List<Expense> get monthExpenses =>
      expenses.where((e) => ymStr(e.date) == currentMonth).toList();

  /// Members to show in spending breakdowns: the configured members PLUS anyone
  /// who has spending this month but isn't (or no longer is) in the list — so a
  /// name mismatch can never hide someone's spending.
  List<String> get breakdownMembers {
    final list = <String>[...members];
    for (final e in monthExpenses) {
      final mm = e.mem.trim();
      if (mm.isNotEmpty && !list.contains(mm)) list.add(mm);
    }
    return list;
  }

  List<String> get monthOptions =>
      buildMonths(currentMonth, expenses.map((e) => ymStr(e.date)));

  MonthSummary get summary => MonthSummary.compute(
        monthExpenses: monthExpenses,
        members: members,
        budgets: currentBudgets,
        incomeByMember: currentIncome,
        categories: categories,
        totalOverride: currentOverride,
      );

  // ---- internal -----------------------------------------------------------
  Map<String, Map<String, double>> _numMapMap(dynamic v) {
    final out = <String, Map<String, double>>{};
    if (v is Map) {
      v.forEach((k, inner) {
        out[k.toString()] = _numMap(inner);
      });
    }
    return out;
  }

  Map<String, double> _numMap(dynamic v) {
    final out = <String, double>{};
    if (v is Map) {
      v.forEach((k, val) {
        if (val is num) out[k.toString()] = val.toDouble();
      });
    }
    return out;
  }

  void _clearData() {
    expenses = [];
    incomeByMonth = {};
    budgetsByMonth = {};
    totalOverrideByMonth = {};
    goals = [];
    recurring = [];
    debts = [];
    investments = [];
    todos = [];
    payouts = [];
    fundUses = [];
    shopping = [];
    events = [];
    policies = [];
    familyDates = [];
    settlements = [];
    allowances = {};
    _recurringRan = false;
    currentMonth = ym(DateTime.now());
  }

  void _cancelDataSubs() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
  }

  @override
  void dispose() {
    _alertTimer?.cancel();
    _cancelDataSubs();
    _authSub?.cancel();
    super.dispose();
  }
}

enum UpcomingKind { bill, emi, premium, date }

/// One row of the Dashboard's "Coming up" card.
class UpcomingItem {
  final DateTime date;
  final String title;
  final String detail;
  final UpcomingKind kind;
  const UpcomingItem(this.date, this.title, this.detail, this.kind);
}
