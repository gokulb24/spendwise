import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:family_expense_tracker/state/app_model.dart';

/// Let the async authStateChanges listener deliver the signed-in user.
Future<void> _settleAuth() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Verifies the hardened join flow: creating a family publishes an
/// `invites/{code}` lookup doc, and a second user can join purely from that
/// code (without ever reading/listing the families collection).
void main() {
  test('create publishes invite lookup; second user joins by code', () async {
    final db = FakeFirebaseFirestore();

    // ---- Owner creates a family --------------------------------------------
    final ownerAuth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(uid: 'owner', email: 'owner@x.com', displayName: 'Owner'),
    );
    final owner = AppModel(auth: ownerAuth, db: db);
    await _settleAuth();
    await owner.createFamily('The Sharmas', ['Owner', 'Sibling']);

    // The family now exists and carries an invite code.
    final fams = await db.collection('families').get();
    expect(fams.docs.length, 1);
    final fid = fams.docs.first.id;
    final code = fams.docs.first.data()['inviteCode'] as String;
    expect(code, isNotEmpty);

    // A public invite lookup doc maps that code -> family id (and nothing more).
    final invite = await db.collection('invites').doc(code).get();
    expect(invite.exists, true);
    expect(invite.data(), {'familyId': fid});

    // ---- A second user joins with the code ---------------------------------
    final joinerAuth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(uid: 'joiner', email: 'joiner@x.com', displayName: 'Joiner'),
    );
    final joiner = AppModel(auth: joinerAuth, db: db);
    await _settleAuth();

    // lower-case + whitespace should still resolve.
    final err = await joiner.joinFamily('  ${code.toLowerCase()}  ');
    expect(err, isNull);

    // The joiner is now a member of the same family.
    final famDoc = await db.collection('families').doc(fid).get();
    final members = (famDoc.data()!['members'] as Map).keys.toSet();
    expect(members, {'owner', 'joiner'});

    // And their profile points at the family.
    final joinerProfile = await db.collection('users').doc('joiner').get();
    expect(joinerProfile.data()!['familyId'], fid);

    // The join entry carries the code (the security rules require it).
    expect((famDoc.data()!['members'] as Map)['joiner']['inviteCode'], code);
  });

  test('owner can rotate the invite code and remove someone', () async {
    final db = FakeFirebaseFirestore();
    final ownerAuth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(uid: 'owner', email: 'o@x.com', displayName: 'Owner'),
    );
    final owner = AppModel(auth: ownerAuth, db: db);
    await _settleAuth();
    await owner.createFamily('Fam', ['Owner']);
    await _settleAuth();
    final fid = (await db.collection('families').get()).docs.first.id;
    final oldCode = owner.family!.inviteCode;

    final joiner = AppModel(
        auth: MockFirebaseAuth(
            signedIn: true,
            mockUser: MockUser(uid: 'j', email: 'j@x.com', displayName: 'J')),
        db: db);
    await _settleAuth();
    expect(await joiner.joinFamily(oldCode), isNull);
    await _settleAuth();
    expect(owner.isOwner, isTrue);
    expect(joiner.isOwner, isFalse);
    expect(owner.accessList.keys.toSet(), {'owner', 'j'});

    // Rotate: new lookup exists, old one is gone, family carries the new code.
    final newCode = await owner.regenerateInviteCode();
    expect(newCode, isNot(oldCode));
    expect((await db.collection('invites').doc(newCode).get()).data(),
        {'familyId': fid});
    expect((await db.collection('invites').doc(oldCode).get()).exists, isFalse);
    expect(await joiner.joinFamily(oldCode), 'No family found with that code.');

    // Remove access.
    await owner.removeAccess('j');
    final members =
        ((await db.collection('families').doc(fid).get()).data()!['members']
                as Map)
            .keys
            .toSet();
    expect(members, {'owner'});
    expect(() => joiner.regenerateInviteCode(), throwsStateError);
  });

  test('joining with an unknown code returns a friendly error', () async {
    final db = FakeFirebaseFirestore();
    final auth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(uid: 'u', email: 'u@x.com', displayName: 'U'),
    );
    final model = AppModel(auth: auth, db: db);
    await _settleAuth();
    final err = await model.joinFamily('NOPE99');
    expect(err, 'No family found with that code.');
  });
}
