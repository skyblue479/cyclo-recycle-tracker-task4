# Task 4 — Phase E system integration (E1)

Date: 26 December 2026
Branch: task4/database-syahmi
Status: E1 implementation committed; local runtime and test verification pending.

## E1 scope
Keep the normal lib/main.dart production-connected identity preview unchanged by default. Launch the same CycloApp authentication screens using a separate debug web entry point, lib/tools/cyclo_integration_app.dart. This initializes only a named demo-cyclo-e1 Firebase app, configures Auth and Firestore emulators before use, injects those exact SDK clients into the identity service and repository factory, and refuses non-web/release mode. Auth persistence is disabled for this isolated entry; sign-in is required after browser refresh. Never use live account credentials in it. No production rules deployment, billing changes, or live write integration is authorized.

After successful authentication, a keyed IntegrationSessionGate owns one FirestoreCycloRepository per UID and scope. User scope verifies the profile/wallet; admin scope verifies the server role. Both load the catalogue before displaying a read-only diagnostic summary. Repository errors show retry rather than fake values. Account changes, sign-out and role revocation invalidate or dispose the repository; no privileged route stack exists in this diagnostic slice. E2 will replace the diagnostic body with actual user module integration, and later E4 will mount admin management pages. Explicit nested-route cleanup on revocation/logout is required when those routes are enabled.

## UI migration audit
- lib/main.dart: CycloApp currently owns an InMemoryCycloRepository for baseline/identity preview. IntegrationSessionGate is optional, and real main() does not enable it. Preserve legacy widget-test injection.
- MainNavigation currently filters records and notifications using username; use Auth UID for persistent mode. Its local derived totals and local redemption data cannot authorize spending. Source authoritative wallet from Firestore.
- Home/Profile/History: map persistent reads, render loading/error/empty states and ensure retries, not zero placeholders on failure.
- RecycleScreen: dynamic active catalogue and stable IDs; legacy createSubmission with raw bytes is unsupported. Keep photo-dependent writes gated until Phase F. A metadata-only fixture is not a complete submission.
- RewardsScreen: hardcoded presentation vouchers and local receipt list must be replaced with persistent catalogue/history; preserve user-confirmed operation ID across uncertain retries, including restart strategy, and reject stale cost.
- Notification read/hide callbacks must await write results; shared broadcasts remain immutable.
- AdminDashboardScreen and admin record/verification/edit/centre/material/notification screens: replace preview data with admin-scoped reads, preserve role validation and handle all async errors; close privileged nested routes on revocation, logout, or account switch. Recheck server data and wallet on mutation. Do not use admin display name as authority.
- Live writes remain disabled until Phase F/G release gate. E1 uses local test fixtures only.

## E1 runbook (Windows PowerShell, repository root)

1. Pull the branch, run widget test and analyzer. Expected 8 new gate tests; full regression target 203 if no other tests changed.

```powershell
git pull --ff-only origin task4/database-syahmi
flutter pub get
flutter test test/integration_session_gate_test.dart --reporter expanded
flutter analyze
```

2. Terminal A, leave running. Separate ports from C8 (8088); do not run this with a real project ID.

```powershell
firebase emulators:start --config firebase.e1.json --project demo-cyclo-e1 --only auth,firestore
```

3. Terminal B, seed local catalogue (18 create-only docs) and synthetic admin. Node dependencies are the existing rules-test dependencies. If not installed, run npm install in scripts/rules-tests first.

```powershell
$env:FIRESTORE_EMULATOR_HOST = "127.0.0.1:8089"
$env:FIREBASE_AUTH_EMULATOR_HOST = "127.0.0.1:9099"
$env:GCLOUD_PROJECT = "demo-cyclo-e1"
node scripts/rules-tests/seed-e1-emulator.mjs
```

First run: catalogue created=18 skipped=0 total=18; local admin role created. Repeat: created=0 skipped=18, role already exists (unless manually modified). The seeder uses the local Auth REST endpoint and a rules-disabled emulator test context, no cloud credentials or live access. It never clears collections or overwrites existing catalogue docs. An existing inactive local admin is not silently reactivated. Data is ephemeral unless emulator export/import is explicitly configured.

4. Terminal B, launch the debug web app. Do not use normal main.dart.

```powershell
flutter run -d chrome --web-hostname=127.0.0.1 --web-port=8767 -t lib/tools/cyclo_integration_app.dart
```

Emulator UI: http://127.0.0.1:4001
Expected startup log: E1 EMULATOR ONLY: demo-cyclo-e1 / Auth 9099 / Firestore 8089.

5. Register a new local-only test user using the actual CYCLO registration screen (e.g. Local Tester / local-tester / local-tester@example.test / Local-Test-2026!). Never reuse personal credentials. E1 gate should show USER, profile local-tester, available points 0, materials 4, centres 2, vouchers 12. Sign out, sign in again (email), confirm the same values. Sign out and enter Admin Portal. Local admin email admin-e1@example.test, password Cyclo-E1-Local-2026! (synthetic emulator fixture only). Gate should show ADMIN, 4/2/12 catalogue counts, no user wallet. Normal user credentials must not open admin gate. Sign out; protected data disappears. Refresh browser; local auth is intentionally not persisted.

6. Capture EVID-E01 widget output/analyzer, EVID-E02 user/admin gate screenshots and local emulator seed/startup output. E1 does not test actual user/admin module writes. Stop Flutter with q and emulator with Ctrl+C when finished. Remove Terminal B environment variables before using unrelated Firebase commands.

```powershell
Remove-Item Env:FIRESTORE_EMULATOR_HOST,Env:FIREBASE_AUTH_EMULATOR_HOST,Env:GCLOUD_PROJECT -ErrorAction SilentlyContinue
```

## Planned phases
E1 isolated environment and session gate; E2 user reads and authoritative wallet; E3 persistent rewards and notification UI; E4 admin module; E5 cross-module workflows and transaction feedback; E6 runtime verification including actual Flutter SDK writes in emulator (Android separately); E7 closeout. Keep evidence storage, deployment, index readiness, billing and catalogue hardening explicitly gated. E1 local test results must be supplied before closeout.
