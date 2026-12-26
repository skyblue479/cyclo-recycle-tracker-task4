# Task 4 — Phase D closeout: Firestore repository implementation

Date: 26 December 2026 (Malaysia)
Branch: task4/database-syahmi
Status: scoped repository implementation and local regression verified; ready for controlled Phase E integration, not live release.

## 1. Scope and architecture

The existing CycloRepository contract remains the UI boundary. FirestoreCycloRepository provides an authenticated UID-scoped adapter, backed by FirebaseCatalogueSource and explicit read/write capability interfaces. InMemoryCycloRepository remains available for legacy baseline tests. The main application still uses the Phase C identity preview; it has not switched to persistent application data.

Data flow: Flutter UI -> CycloRepository / FirestoreCycloRepository -> FirebaseCatalogueSource -> Firebase Authentication + Cloud Firestore. Firestore Security Rules enforce ownership, role checks, document schemas and cross-document atomic transaction invariants. FirebaseIdentityService remains responsible for credentials, profile registration and role checks. The adapter never stores a password in persistent profile data.

The nine top-level collections are users, admins, usernames, materials, recycling_centres, records, notifications, vouchers and redemptions. Individual notification read/hidden state lives in users/{uid}/notification_states/{notificationId}. Stable IDs and historical snapshots are preserved; the authoritative wallet is users/{uid}, not a client-side total calculated from display records.

## 2. Checkpoint closeout

| Checkpoint | Deliverable | Status |
|---|---|---|
| D1 | Repository migration plan and contract audit | Complete |
| D2 | Catalogue/user/record/notification/redemption models and validation | Complete for implemented fields |
| D3 | UID-scoped adapter, cache invalidation and guarded refresh | Complete |
| D4 | Server catalogue probe | 12/12 checks passed |
| D5 | Owner profile/wallet, history, notifications and redemptions | 12/12 live read probe checks; local regression passed |
| D6 | Admin role, directory and dashboard metrics | 12/12 admin and 4/4 normal-user live read checks; local regression passed |
| D7 | Scoped writes and transaction integrity | Complete for supported operations; see boundaries |
| D8 | Full local regression, analyzer and web build | 195/195 Flutter tests; 204/204 rules cases; analyzer clean; web build succeeded |
| D9 | This closeout and Phase E integration handoff | Complete |

Live read probes were separate development entry points. User history/redemptions and admin records/notices were empty during the reported live probe runs. Non-empty mapping and transactional behavior were tested using local fixtures; no live write test is inferred from empty reads.

## 3. Repository capability matrix

| Area | Read | Create | Update | Delete |
|---|---|---|---|---|
| User profiles / wallet | Owner or active admin directory | Atomic profile + username registration through identity service | Wallet changes only via linked operations | Not enabled |
| Admin roles | Server-validated role / active admin directory | Trusted operator provisioning only | Trusted operator only | Not enabled through client |
| Materials | Authenticated catalogue | Active admin | Active admin | Soft deactivate |
| Recycling centres | Authenticated catalogue | Active admin | Active admin | Soft deactivate |
| Recycling records | Owner non-deleted records / admin non-deleted directory | Owner metadata staging only | Active admin verification/correction | Active admin soft delete and credit reversal |
| Notifications | Owner personal + broadcast / admin system notices | Admin broadcast or linked record event | Owner read/hidden subdocument only | Owner hide; shared document immutable |
| Vouchers | Authenticated catalogue | Trusted catalogue seed/operator | Trusted operator | Not enabled through client |
| Redemptions | Owner history; rules also permit active admin reads | Owner atomic debit + immutable receipt | Denied | Denied |
| Username reservations | Scoped identity workflow | Atomic with registration | Denied | Denied |

The repository exposes refreshCatalogue, refreshOwnProfile, refreshOwnHistory, refreshOwnNotifications, refreshOwnRedemptions, verifyAdminSession, refreshAdminDirectory and refreshSystemNotifications. Explicit session invalidation, server-only reads, coalesced reads, immutable mapped snapshots, loading/error states and UID checks guard against stale-session cache disclosure. Admin authorization is checked server-side, with revocation observed via server-confirmed role snapshots; offline revocation is not instantaneous.

Unsupported legacy mutations (direct user/admin management, synchronous admin authentication and photo-based createSubmission) must not be re-enabled through a demo fallback. createStagedSubmission writes metadata with null evidence; real evidence attachment belongs to Phase F. The UI must not present staged metadata as a complete evidence-bearing submission.

## 4. Transaction invariants

- Registration: profile and normalized username reservation are coupled; counters start at zero.
- Initial verification: REC operation ID links pending record transition, immutable personal notification and, for approval, exact wallet credit. Rejection does not credit points. Evidence reference is required before approval.
- Correction/deletion: fresh ADJ operation ID links record, immutable audit notice and any nonzero signed wallet delta. Original submission and evidence metadata remain immutable. Existing approved material retains its verified historical rate; changed material or new approval uses the current rate. Soft deletion retains historical award but removes credited contribution. Reversal is denied if it would make available points negative.
- Redemption: RDM operation ID links owner debit and immutable receipt; catalogue cost must be authoritative and the repository checks the expected displayed cost. Same-ID retry requires matching server-confirmed receipt. Earned stays unchanged; spent increases by voucher cost. Approximate 30-day expiry, with five-minute tolerance around server commit time. Codes are demo identifiers, not merchant credentials.
- Wallet reconciliation for zero-initialized test accounts: earned equals non-deleted credited awards, spent equals redemption costs, available equals earned minus spent, and available cannot be negative.
- Notifications: shared documents immutable, independent per-owner monotonic read/hidden state. Adjustment notices preserve credited contributions before/after, signed delta and status changes; not a full record version history.
- Permission denials, role revocation, replay, partial writes, forged owner/amount/rate and conflicting concurrent transactions were exercised by local tests.

## 5. Automated test evidence

Developer terminal output supplied on 26 December 2026, after pulling through commit 1d8c586:

| Rules suite | Passed |
|---|---:|
| C8 authentication/authorization | 20/20 |
| D5 owner queries | 16/16 |
| D6 admin queries | 16/16 |
| D7.1 notification writes | 16/16 |
| D7.2 catalogue writes | 20/20 |
| D7.3 announcements | 16/16 |
| D7.4 staged submission | 18/18 |
| D7.5 verification | 23/23 |
| D7.6 adjustment | 22/22 |
| D7.7 redemption | 20/20 |
| D7.8 lifecycle | 17/17 |
| Total | 204/204 |

Rules regression: 11/11 suites, exit code 0. Expected negative-test PERMISSION_DENIED messages are not failures.

| Flutter test slice | Passed |
|---|---:|
| Baseline repository and widgets | 13 |
| D2 catalogue mapping | 10 |
| D3 repository foundation | 10 |
| D5.1 profile/wallet | 11 |
| D5.2 history | 12 |
| D5.3 notifications | 12 |
| D5.4 redemption history | 13 |
| D6.1 admin role | 11 |
| D6.2 directory | 13 |
| D6.3 dashboard | 13 |
| D7.1 notification state | 8 |
| D7.2 catalogue writes | 13 |
| D7.3 announcements | 10 |
| D7.4 staged submission | 10 |
| D7.5 verification | 12 |
| D7.6 adjustment | 12 |
| D7.7 redemption | 12 |
| Total | 195 |

Full Flutter test result: +195: All tests passed! (24s reported). Static analysis: No issues found! Web build: Built build\\web (55.7s compilation reported); Wasm dry run succeeded, not a separate Wasm runtime test. Combined distinct automated cases in the two suites: 399/399. This count excludes repeated runs and separate live read probes. Flutter tests use fake sources for repository behavior, and local JavaScript SDK tests exercise Firestore rules; this is not full Flutter-to-live-Firestore end-to-end testing or a complete security assessment.

D7.8 actual standalone lifecycle: after registration, approval, correction, redemption, reversal denial, additional credit and soft deletion, the mixed-operation race began with earned=700, spent=200, available=500. Redemption won the race, correction was denied, and reconciliation confirmed earned=700, spent=400, available=300. Bob remained at zero. Evidence attachment was simulated by an explicitly privileged emulator-only fixture; no real object was stored.

## 6. Evidence index

| ID | Evidence |
|---|---|
| EVID-D01 | D1–D3 migration/design and catalogue/foundation tests (retain source and local output if available) |
| EVID-D02 | D4 authenticated catalogue probe, 12/12 |
| EVID-D03 | D5 owner repository probe, 12/12 |
| EVID-D04 | D5 owner query rules, 16/16 confirmed in final regression |
| EVID-D05 | D6 admin repository probe, 12/12 |
| EVID-D06 | D6 normal-user scope probe, 4/4 |
| EVID-D07 | D6 admin query rules, 16/16 confirmed in final regression |
| EVID-D08 | Notification state writes, 24 cases |
| EVID-D09 | Catalogue writes, 33 cases |
| EVID-D10 | Announcement writes, 26 cases |
| EVID-D11 | Staged submission, 28 cases including D8 confirmation |
| EVID-D12 | Verification and wallet credit, 35 cases |
| EVID-D13 | Adjustment and wallet reversal, 34 cases |
| EVID-D14 | Redemption and double-spending protection, 32 cases |
| EVID-D15 | Transaction lifecycle, 17 cases |
| EVID-D16 | Comprehensive rules regression, 204 cases |
| EVID-D17 | Full Flutter regression, 195 cases |
| EVID-D18 | Static analysis, zero issues |
| EVID-D19 | Web build compatibility |

Keep raw logs/screenshots separately, redact credentials and personal identifiers. The table indexes evidence, not embedded evidence files; overlapping case counts must not be added to the regression total.

## 7. Reproduction (PowerShell, repository root)

```powershell
git pull --ff-only origin task4/database-syahmi
flutter pub get
# If rules-test dependencies are not installed:
Push-Location .\scripts\rules-tests
npm install
Pop-Location
firebase emulators:exec --config firebase.c8.json --project demo-cyclo-c8 --only firestore "node scripts/rules-tests/run-regression.mjs"
flutter test --concurrency=1 --reporter expanded
flutter analyze
flutter build web
```

The emulator scripts require 127.0.0.1:8088 and use demo-cyclo-c8. Do not run synthetic fixtures against the live project. Do not deploy rules merely to reproduce local tests. Keep the tested Flutter/SDK environment; verify dependency lockfile handling before handoff.

## 8. Phase E handoff and release gates

Recommended E sequence:
1. Audit actual UI call sites and build a session-bound repository factory/lifecycle; preserve legacy test injection. Add separate emulator configuration for full application integration, with no accidental production writes.
2. Replace user catalogue/profile/history/notification reads and derived wallet balances with server-backed values; render explicit loading, empty, error and retry states. Bind user filtering to Auth UID.
3. Replace hardcoded voucher catalogue and local redemption history; keep operation ID stable across uncertain retries, disable duplicate confirmation and surface authoritative price changes. Test Flutter SDK against emulator before live writes.
4. Switch admin dashboard/directory/metrics and catalogue/announcement management to admin-scoped adapter, with real UID attribution and revocation handling.
5. Connect correction/rejection/deletion with error handling and refresh; enforce evidence gate, retain staged-only submission boundary until Phase F, and confirm stale-edit behavior. Test both account routes and cross-account cache isolation.
6. Run Flutter integration checks on web and Android. Only enable live writes after the storage/security deployment gate and group approval; preserve a tested rollback configuration.

Open risks / dependencies:
- No Phase D write rules have been deployed to live Firebase. Earlier Phase C scoped live rules remain the last known deployed baseline; verify actual live rule revision before rollout.
- Actual Flutter SDK transaction writers have not been exercised end-to-end against an emulator or live Firestore; fake-source tests and JS rules tests are complementary, not interchangeable.
- Evidence storage/billing/location and trusted attachment design are unresolved. A nonempty trusted reference is not proof that an object exists. No fake evidence in live data. Photo-based legacy submission stays disabled.
- Catalogue duplicate names and dependent-centre protections are repository-level checks; direct or concurrent authorized admin writes may violate these cross-catalogue constraints. Harden or redesign in Phase G.
- Last-successful-edit concurrency policy, stale-edit UX and ambiguous outcome handling remain integration/hardening items. Operation ID persistence across app restart for redemptions must be addressed.
- Verify deployed composite-index readiness, repeat seed idempotency, database region and billing. Emulator query success is not production index verification.
- Android runtime and release build are unverified. Full Flutter regression/web compilation are now verified for the pre-integration app.
- Group confirmation required for email-only login vs username requirement, points reversal policy, historical rate policy and storage decision. No automatic voucher refund or real merchant redemption.
- Admin provisioning/role changes stay trusted operator operations. No passwords, tokens or service account secrets in repo or screenshots.
- Academic report sections 6.0 (6.1–6.4), 7.1, 7.5 must reflect actual completed behavior after Phases E–H. Do not describe local tests as production deployment.

Phase D is closed within its defined scope. Phase E begins with controlled integration, not a production release.
