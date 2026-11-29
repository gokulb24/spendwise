import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../data/constants.dart';
import '../models/debt.dart';
import '../models/expense.dart';
import '../models/family.dart';
import '../models/fund_use.dart';
import '../models/goal.dart';
import '../models/investment.dart';
import '../models/payout.dart';
import '../models/recurring.dart';
import '../models/todo.dart';
import '../services/notification_service.dart';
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
      await GoogleSignIn.instance.signOut();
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
      notifyListeners();
    }));

    _subs.add(fref.collection('expenses').snapshots().listen((snap) {
      expenses = snap.docs
          .map((d) => Expense.fromMap(d.id, d.data()))
          .toList();
      fromCache = snap.metadata.isFromCache;
      notifyListeners();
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
    }));

    _subs.add(fref.collection('debts').snapshots().listen((snap) {
      debts = snap.docs.map((d) => Debt.fromMap(d.id, d.data())).toList()
        ..sort((a, b) => b.outstanding.compareTo(a.outstanding));
      notifyListeners();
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
      NotificationService.rescheduleAll(todos.where((t) => !t.done).toList());
    }));
    _adoptOldReminders(fref, uid);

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
        next = Recurring.advance(next, r.frequency);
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
    _cancelDataSubs();
    _authSub?.cancel();
    super.dispose();
  }
}
