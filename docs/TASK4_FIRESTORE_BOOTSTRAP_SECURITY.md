# CYCLO — B7 bootstrap Firestore security and indexes

Status: initial source configuration committed, not yet deployed or verified from the local CLI.

## Scope

- firestore.rules: rules version 2; authenticated catalogue reads; owner-scoped private reads; active provisioned admin reads; unknown paths denied; all application client writes denied.
- firestore.indexes.json: ten initial collection-scope composite indexes based on proposed B6 query patterns. Adjust after repository queries are implemented. These are not performance measurements.
- firebase.json: existing FlutterFire platform configuration preserved; Firestore rule/index file references added.
- No changes to app UI, Firebase Auth setup, production data or storage.

## Deployment from the authorized developer workstation

Review the existing cloud rules in Firebase Console before deploying, because this operation replaces them. Confirm project cyclo-database-5cc2d is the intended development project. Do not use --force or approve deletion of unrelated indexes.

```powershell
git pull --ff-only origin task4/database-syahmi
firebase deploy --only firestore:rules --project cyclo-database-5cc2d
firebase deploy --only firestore:indexes --project cyclo-database-5cc2d
firebase firestore:indexes --project cyclo-database-5cc2d
```

Check Firestore Indexes in Console for build status. A deployment success is not proof that rules authorize the correct requests or that indexes are ready. Capture terminal and console evidence without exposing real user data.

## Security verification plan (pending)

Use Firebase Rules Playground or emulator with dummy fixtures; do not weaken live rules for testing. Test anonymous denial, user A own profile and record reads, cross-user denial, deleted-record denial for regular users, authenticated catalogue reads, private notification isolation, broadcast reads, owner-only notification state reads, active versus inactive admin reads, all client writes denied and unknown path denial. Owner record list queries must include user_id == authenticated UID and is_deleted == false; personal notification queries constrain recipient_uid, broadcast queries constrain recipient_uid to null. Admin role is determined by provisioned admins/{uid}. Rules are not filters.

## Deferred write access

This is intentionally a read-only bootstrap policy, not the final application security policy. Authentication registration profile writes, notification state updates, submission CRUD, wallet mutations, redemptions, catalog management and other writes require further explicit rules or trusted backend implementation and negative tests. Firebase Admin SDK / IAM-authorized console access bypasses client rules; restrict those credentials separately. Never place a service account key in Git.

Report mapping: sections 6.1, 6.3, 7.1 and later 7.5. Final evidence must reflect deployed and tested behavior, not merely these source files.
