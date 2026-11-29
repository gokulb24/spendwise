# Firestore rules tests

Runs `../firestore.rules` in the local Firestore emulator against 59 cases
(join by code, takeover attempts, member/owner permissions, invite hijacking,
private to-dos and dates, view-only members).
Needs Node.js and Java 21+.

```bash
npm install
npm test
```

Run this after every rules change, before `firebase deploy --only firestore:rules`.
