// Firestore security-rules tests for SpendWise, run against the emulator.
import { readFileSync } from 'node:fs';
import {
  initializeTestEnvironment, assertSucceeds, assertFails,
} from '@firebase/rules-unit-testing';
import {
  doc, getDoc, setDoc, updateDoc, deleteDoc, collection, getDocs,
  deleteField,
} from 'firebase/firestore';

const RULES = process.argv[2];
const env = await initializeTestEnvironment({
  projectId: 'demo-spendwise',
  firestore: { rules: readFileSync(RULES, 'utf8'), host: '127.0.0.1', port: 8080 },
});

const CODE = 'ABCD2345';
const db = (uid) => env.authenticatedContext(uid).firestore();
const anon = () => env.unauthenticatedContext().firestore();

async function seed() {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const a = ctx.firestore();
    await setDoc(doc(a, 'families/F'), {
      name: 'Fam', ownerUid: 'owner', inviteCode: CODE, memberNames: ['A'],
      members: { owner: { name: 'O' }, mem: { name: 'M' } },
    });
    await setDoc(doc(a, 'invites', CODE), { familyId: 'F' });
    await setDoc(doc(a, 'families/F/expenses/e1'), { amount: 10 });
    await setDoc(doc(a, 'families/OTHER'), {
      name: 'Other', ownerUid: 'otherOwner', inviteCode: 'ZZZZ9999',
      members: { otherOwner: {} },
    });
  });
}

const results = [];
async function t(name, fn) {
  await seed();
  try { await fn(); results.push(['PASS', name]); }
  catch (e) { results.push(['FAIL', name + ' :: ' + (e.message || e).split('\n')[0]]); }
}
const join = (uid, code) => setDoc(doc(db(uid), 'families/F'),
  { members: { [uid]: { name: uid, email: '', inviteCode: code } } }, { merge: true });

// ---------- reading ----------
await t('outsider cannot read a family', () => assertFails(getDoc(doc(db('x'), 'families/F'))));
await t('nobody can list families', () => assertFails(getDocs(collection(db('owner'), 'families'))));
await t('signed-out user cannot read invites', () => assertFails(getDoc(doc(anon(), 'invites', CODE))));
await t('signed-in user can look up an invite code', () => assertSucceeds(getDoc(doc(db('x'), 'invites', CODE))));
await t('nobody can list invites', () => assertFails(getDocs(collection(db('x'), 'invites'))));
await t('member can read family + expenses', async () => {
  await assertSucceeds(getDoc(doc(db('mem'), 'families/F')));
  await assertSucceeds(getDoc(doc(db('mem'), 'families/F/expenses/e1')));
});
await t('outsider cannot read expenses', () => assertFails(getDoc(doc(db('x'), 'families/F/expenses/e1'))));

// ---------- joining ----------
await t('join with the current code succeeds', () => assertSucceeds(join('x', CODE)));
await t('join with a wrong code fails', () => assertFails(join('x', 'WRONG123')));
await t('join without a code fails', () => assertFails(setDoc(doc(db('x'), 'families/F'),
  { members: { x: { name: 'x' } } }, { merge: true })));
await t('TAKEOVER: outsider replacing the members map fails', () => assertFails(
  updateDoc(doc(db('x'), 'families/F'), { members: { x: { inviteCode: CODE } } })));
await t('outsider adding someone else fails', () => assertFails(setDoc(doc(db('x'), 'families/F'),
  { members: { y: { inviteCode: CODE } } }, { merge: true })));
await t('outsider joining + renaming the family fails', () => assertFails(setDoc(doc(db('x'), 'families/F'),
  { name: 'Hacked', members: { x: { inviteCode: CODE } } }, { merge: true })));
await t('outsider cannot touch inviteCode/owner while joining', () => assertFails(setDoc(doc(db('x'), 'families/F'),
  { ownerUid: 'x', members: { x: { inviteCode: CODE } } }, { merge: true })));

// ---------- members (non-owner) ----------
await t('member can rename family / edit content', () => assertSucceeds(
  updateDoc(doc(db('mem'), 'families/F'), { name: 'Renamed', memberNames: ['A', 'B'] })));
await t('member can write expenses', () => assertSucceeds(
  setDoc(doc(db('mem'), 'families/F/expenses/e2'), { amount: 5 })));
await t('member cannot remove another member', () => assertFails(
  updateDoc(doc(db('mem'), 'families/F'), { 'members.owner': deleteField() })));
await t('member can leave (remove self)', () => assertSucceeds(
  updateDoc(doc(db('mem'), 'families/F'), { 'members.mem': deleteField() })));
await t('member cannot change the invite code', () => assertFails(
  updateDoc(doc(db('mem'), 'families/F'), { inviteCode: 'MINE5678' })));
await t('member cannot make themselves owner', () => assertFails(
  updateDoc(doc(db('mem'), 'families/F'), { ownerUid: 'mem' })));
await t('member cannot delete the family', () => assertFails(deleteDoc(doc(db('mem'), 'families/F'))));

// ---------- owner ----------
await t('owner can remove a member', () => assertSucceeds(
  updateDoc(doc(db('owner'), 'families/F'), { 'members.mem': deleteField() })));
await t('removed member loses access to expenses', async () => {
  await updateDoc(doc(db('owner'), 'families/F'), { 'members.mem': deleteField() });
  await assertFails(getDoc(doc(db('mem'), 'families/F/expenses/e1')));
});
await t('owner cannot remove themselves', () => assertFails(
  updateDoc(doc(db('owner'), 'families/F'), { 'members.owner': deleteField() })));
await t('owner cannot hand ownership away', () => assertFails(
  updateDoc(doc(db('owner'), 'families/F'), { ownerUid: 'mem' })));
await t('owner rotates code; old code stops working', async () => {
  const o = db('owner');
  await assertSucceeds(updateDoc(doc(o, 'families/F'), { inviteCode: 'NEWC2345' }));
  await assertSucceeds(setDoc(doc(o, 'invites', 'NEWC2345'), { familyId: 'F' }));
  await assertSucceeds(deleteDoc(doc(o, 'invites', CODE)));
  await assertFails(join('x', CODE));
  await assertSucceeds(join('x', 'NEWC2345'));
});
await t('owner can delete the family', () => assertSucceeds(deleteDoc(doc(db('owner'), 'families/F'))));

// ---------- invites ----------
await t('invite must match the family\'s current code', () => assertFails(
  setDoc(doc(db('owner'), 'invites', 'OTHR2345'), { familyId: 'F' })));
await t('non-owner cannot publish an invite', () => assertFails(
  setDoc(doc(db('mem'), 'invites', CODE + 'X'), { familyId: 'F' })));
await t('HIJACK: cannot repoint another family\'s code', () => assertFails(
  setDoc(doc(db('otherOwner'), 'invites', CODE), { familyId: 'OTHER' })));
await t('invite may hold only familyId', async () => {
  await env.withSecurityRulesDisabled((c) => deleteDoc(doc(c.firestore(), 'invites', CODE)));
  await assertFails(setDoc(doc(db('owner'), 'invites', CODE), { familyId: 'F', extra: 1 }));
});
await t('non-owner cannot delete an invite', () => assertFails(deleteDoc(doc(db('mem'), 'invites', CODE))));

// ---------- family creation ----------
await t('create family with code succeeds', () => assertSucceeds(setDoc(doc(db('new'), 'families/N'),
  { name: 'N', ownerUid: 'new', inviteCode: 'NNNN2345', members: { new: {} } })));
await t('create family without code fails', () => assertFails(setDoc(doc(db('new'), 'families/N'),
  { name: 'N', ownerUid: 'new', members: { new: {} } })));
await t('create family owned by someone else fails', () => assertFails(setDoc(doc(db('new'), 'families/N'),
  { name: 'N', ownerUid: 'owner', inviteCode: 'NNNN2345', members: { new: {} } })));

// ---------- to-dos are private to their owner ----------
const todo = (owner) => ({ owner, title: 'Pay rent', note: '', date: '2026-12-01',
  hour: 10, minute: 0, done: false });
await t('member can add own to-do', () => assertSucceeds(
  setDoc(doc(db('mem'), 'families/F/todos/t1'), todo('mem'))));
await t('cannot add a to-do for someone else', () => assertFails(
  setDoc(doc(db('mem'), 'families/F/todos/t1'), todo('owner'))));
await t('owner of a to-do can read and tick it', async () => {
  await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), 'families/F/todos/t1'), todo('mem')));
  await assertSucceeds(getDoc(doc(db('mem'), 'families/F/todos/t1')));
  await assertSucceeds(updateDoc(doc(db('mem'), 'families/F/todos/t1'), { done: true }));
});
await t('other family member cannot read my to-do', async () => {
  await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), 'families/F/todos/t1'), todo('mem')));
  await assertFails(getDoc(doc(db('owner'), 'families/F/todos/t1')));
});
await t('other family member cannot change or delete my to-do', async () => {
  await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), 'families/F/todos/t1'), todo('mem')));
  await assertFails(updateDoc(doc(db('owner'), 'families/F/todos/t1'), { done: true }));
  await assertFails(deleteDoc(doc(db('owner'), 'families/F/todos/t1')));
});
await t('cannot list every to-do in the family', () => assertFails(
  getDocs(collection(db('owner'), 'families/F/todos'))));
await t('non-member cannot add a to-do', () => assertFails(
  setDoc(doc(db('stranger'), 'families/F/todos/t2'), todo('stranger'))));
await t('other family data still shared with members', () => assertSucceeds(
  getDoc(doc(db('mem'), 'families/F/expenses/e1'))));

// ---------- view-only members ----------
async function makeViewer() {
  await env.withSecurityRulesDisabled((c) => updateDoc(doc(c.firestore(), 'families/F'), { viewers: ['mem'] }));
}
await t('owner can make a member view-only', () => assertSucceeds(
  updateDoc(doc(db('owner'), 'families/F'), { viewers: ['mem'] })));
await t('member cannot change who is view-only', () => assertFails(
  updateDoc(doc(db('mem'), 'families/F'), { viewers: [] })));
await t('viewer can still read family data', async () => {
  await makeViewer();
  await assertSucceeds(getDoc(doc(db('mem'), 'families/F/expenses/e1')));
});
await t('viewer cannot add or change expenses', async () => {
  await makeViewer();
  await assertFails(setDoc(doc(db('mem'), 'families/F/expenses/e2'), { amount: 5 }));
  await assertFails(updateDoc(doc(db('mem'), 'families/F/expenses/e1'), { amount: 99 }));
});
await t('viewer cannot rename the family', async () => {
  await makeViewer();
  await assertFails(updateDoc(doc(db('mem'), 'families/F'), { name: 'Hacked' }));
});
await t('viewer cannot remove their own view-only status', async () => {
  await makeViewer();
  await assertFails(updateDoc(doc(db('mem'), 'families/F'), { viewers: [] }));
});
await t('viewer can use the shopping list', async () => {
  await makeViewer();
  await assertSucceeds(setDoc(doc(db('mem'), 'families/F/shopping/s1'), { name: 'Milk', done: false }));
});
await t('viewer can keep their own to-dos', async () => {
  await makeViewer();
  await assertSucceeds(setDoc(doc(db('mem'), 'families/F/todos/v1'), todo('mem')));
});
await t('viewer can still leave the family', async () => {
  await makeViewer();
  await assertSucceeds(updateDoc(doc(db('mem'), 'families/F'), { 'members.mem': deleteField() }));
});
await t('editing member can still add expenses', () => assertSucceeds(
  setDoc(doc(db('mem'), 'families/F/expenses/e3'), { amount: 7 })));

// ---------- dates to remember are private ----------
const bday = (owner) => ({ owner, name: 'Appa', type: 'Birthday', month: 7, day: 8 });
await t('member can add their own date', () => assertSucceeds(
  setDoc(doc(db('mem'), 'families/F/dates/d1'), bday('mem'))));
await t('cannot add a date for someone else', () => assertFails(
  setDoc(doc(db('mem'), 'families/F/dates/d1'), bday('owner'))));
await t('other family member cannot read my date', async () => {
  await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), 'families/F/dates/d1'), bday('mem')));
  await assertSucceeds(getDoc(doc(db('mem'), 'families/F/dates/d1')));
  await assertFails(getDoc(doc(db('owner'), 'families/F/dates/d1')));
});
await t('cannot list every date in the family', () => assertFails(
  getDocs(collection(db('owner'), 'families/F/dates'))));
await t('family owner can claim an old unowned date', async () => {
  await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), 'families/F/dates/old'), { name: 'Amma', month: 1, day: 2 }));
  await assertFails(updateDoc(doc(db('mem'), 'families/F/dates/old'), { owner: 'mem' }));
  await assertSucceeds(updateDoc(doc(db('owner'), 'families/F/dates/old'), { owner: 'owner' }));
});
await t('viewer can keep their own dates', async () => {
  await makeViewer();
  await assertSucceeds(setDoc(doc(db('mem'), 'families/F/dates/v1'), bday('mem')));
});

await env.cleanup();
for (const [s, n] of results) console.log(`${s}  ${n}`);
const failed = results.filter((r) => r[0] === 'FAIL').length;
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed ? 1 : 0);
