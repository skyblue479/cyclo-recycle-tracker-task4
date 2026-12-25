# Task 4 — Phase C closeout: authentication and authorization

Date: 25 December 2026
Branch: task4/database-syahmi
Status: Phase C identity implementation and scoped security tests completed; remaining integration and verification gates below.

## Architecture
- Firebase Authentication: email/password, SDK-managed credentials and persisted session.
- Firestore users/{uid}: profile, username, email, zero-initialized protected wallet. No password persisted in Firestore.
- usernames/{normalized}: unique reservation atomically created with the profile.
- admins/{uid}: trusted operator-provisioned active role; clients cannot grant or modify roles.
- Separate user and admin UI entry points. Account switching signs out the prior session.
- Startup restores authentication, checks account and server-side profile/role before rendering dashboard.
- Active administrator role listener accepts server-confirmed snapshots and removes dashboard access when revocation is received. Offline revocation is not immediate.
- Missing profile recovery is available after explicit user sign-in. Failed sign-out locks the dashboard until retry.
- Legacy in-memory repository remains for recycling data and isolated baseline tests; Firebase-mode management, submission and redemption writes remain blocked.

## Checkpoint results

| Checkpoint | Evidence / status |
|---|---|
| C1 | Email login and UID-based identity design implemented; username login change still requires group confirmation |
| C2 | FirebaseIdentityService and atomic profile rules implemented |
| C3 | Developer reported completion of profile and login tests; screenshots showed registration and server read |
| C4 | Developer reported functional UI tests successful except startup refresh; refresh subsequently addressed by C7 |
| C5 | Developer screenshots showed active admin listing allowed and normal user listing denied |
| C6 | Developer reported admin UI integration completed |
| C7 | Developer reported session testing successful (message repeated C7.5; separate C7.6 revocation result not independently evidenced) |
| C8 | Terminal output confirms all 20 local Firestore rules tests passed, exit code 0 |
| C9 | This closeout document |

## C8 automated test evidence

Developer-provided terminal output, 25 December 2026:
- Local demo project: demo-cyclo-c8
- Firestore emulator: 1.23.0, standard edition
- Firebase JS SDK reported: 12.19.0
- Eclipse Temurin JDK 25 installed; emulator launch succeeded after PATH troubleshooting
- C8 SUMMARY: 20 passed, 0 failed, 20 total
- Script exited successfully (code 0)
- Expected permission denials occurred during negative tests; emulator shut down afterwards.
- Tests use synthetic identities and fixtures, not the live database.

| ID | Scenario | Result |
|---|---|---|
| C8-01 | Anonymous catalogue read denied | PASS |
| C8-02 | Authenticated catalogue read allowed | PASS |
| C8-03 | Own profile read allowed | PASS |
| C8-04 | Cross-user profile read denied | PASS |
| C8-05 | Normal user listing denied | PASS |
| C8-06 | Active admin listing allowed | PASS |
| C8-07 | Inactive admin listing denied | PASS |
| C8-08 | Direct wallet credit denied | PASS |
| C8-09 | Normal user cannot create active admin role | PASS |
| C8-10 | Inactive admin cannot reactivate own role | PASS |
| C8-11 | Active admin cannot directly credit wallet yet | PASS |
| C8-12 | Profile without username reservation denied | PASS |
| C8-13 | Username reservation without profile denied | PASS |
| C8-14 | Valid atomic zero-balance registration allowed | PASS |
| C8-15 | Duplicate username registration denied atomically | PASS |
| C8-16 | Nonzero initial wallet denied | PASS |
| C8-17 | Mismatched authenticated email denied | PASS |
| C8-18 | Invalid username format denied | PASS |
| C8-19 | Unknown collection write denied | PASS |
| C8-20 | Client record creation remains blocked in Phase C | PASS |

These tests verify the local rules version under the specified cases. They are not a comprehensive penetration test, live deployment equivalence check, or authentication provider test. Rerun and extend the suite as rules change.

## Reproduction (PowerShell, repository root)

```powershell
git pull --ff-only origin task4/database-syahmi
java -version
Push-Location .\scripts\rules-tests
npm install
Pop-Location
firebase emulators:exec --config firebase.c8.json --project demo-cyclo-c8 --only firestore "node scripts/rules-tests/auth-rules.mjs"
flutter analyze
flutter test --concurrency=1 --reporter expanded
```

The test script refuses to run unless the designated local emulator host is present. Preserve the npm lockfile for repeatable dependency installation when available; lockfile not yet confirmed committed.

## Implementation references
- lib/services/firebase_identity_service.dart
- lib/main.dart
- lib/admin/admin_login_screen.dart
- lib/admin/admin_dashboard_screen.dart
- lib/tools/firebase_identity_probe.dart
- firestore.rules
- firebase.c8.json
- scripts/rules-tests/package.json
- scripts/rules-tests/auth-rules.mjs

## Evidence and remaining gates
- EVID-C01: identity registration, server profile retrieval and wallet initialization.
- EVID-C02: user UI integration, profile recovery and logout.
- EVID-C03: admin provisioning and positive/negative authorization.
- EVID-C04: refresh and logout/session tests; retain separate role revocation evidence.
- EVID-C05: full automated C8 output.
- Redact test emails, personal details and credentials in academic report.
- Full post-integration Flutter regression test and static analysis output remain unconfirmed. Android runtime remains unverified.
- Confirm user/admin session UX and email versus username login with team.
- Persistent Firestore repository, transactional wallet/record updates, voucher redemption, photo storage, and complete integration tests remain for D–H. Re-evaluate offline authorization, cache isolation and token/session revocation when actual privileged data and management routes are enabled.
- Carry forward Phase B outstanding index readiness, seed idempotency, database location/billing and storage decisions.

Phase C is closed for its scoped development milestone; Task 4 is not complete. Phase D should introduce a UID-scoped persistent repository while preserving existing interfaces and retaining write restrictions until tested implementation is ready.
