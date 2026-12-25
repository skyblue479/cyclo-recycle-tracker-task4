# Task 4 — Phase B closeout: database design and setup

Date: 25 December 2026
Branch: task4/database-syahmi
Status: infrastructure and initial catalogue connectivity verified on web; application persistence and full security validation not yet implemented.

## Provisioned environment

| Component | Observed result |
|---|---|
| Firebase project | cyclo-database-5cc2d |
| Firestore database | (default), STANDARD, FIRESTORE_NATIVE |
| Platforms registered | Android and Web |
| Node.js / npm | 22.17.1 / 10.9.2 |
| Firebase CLI / FlutterFire CLI | 16.0.1 / 1.5.0 |
| Firebase SDK dependencies | firebase_core, firebase_auth, cloud_firestore |
| Authentication | Email/password sign-in verified by separate web probe |
| Security rules | Bootstrap read-only client policy compiled and deployed successfully |
| Indexes | 10 composite definitions deployed and listed; readiness not separately verified |
| Catalogue | 18 documents created, no skips or reported errors on initial apply |
| Runtime | Main app launch reported successful; separate connectivity probe verified on Chrome |

Region and billing plan are not independently verified from the supplied CLI output.

## Design and implementation references

- docs/TASK4_FIRESTORE_DESIGN.md — B5 logical data model, proposed redemptions.
- docs/TASK4_FIRESTORE_DATA_DICTIONARY.md — B6 proposed nine collections, field mappings, wallet and transaction invariants.
- docs/TASK4_FIRESTORE_BOOTSTRAP_SECURITY.md — B7 read-only policy and test plan.
- firestore.rules / firestore.indexes.json / firebase.json — deployed bootstrap configuration.
- scripts/catalogue.json / scripts/seed_catalogue.mjs — create-only seed manifest and operator script.
- lib/tools/firebase_connectivity_probe.dart — isolated web/Android development probe.

## Seed results (developer-provided terminal output)

| Collection | Documents created |
|---|---:|
| materials | 4 |
| recycling_centres | 2 |
| vouchers | 12 |
| Total | 18 |

Initial apply: created=18, skipped=0, total=18. Dry run completed before apply. Repeat-run idempotency output not supplied; create-only preconditions are implemented but repeat behavior remains to be verified. No dummy user, admin or transaction records were seeded.

## Connectivity probe (developer-provided screenshot)

The web probe was run on 127.0.0.1:8766 and displayed project cyclo-database-5cc2d. No account identifiers or credentials are reproduced in this document.

| ID | Test | Observed outcome |
|---|---|---|
| TC-B01 | Anonymous catalogue read | PASS: denied |
| TC-B02 | Firebase email/password sign-in | PASS |
| TC-B03 | Materials server read | PASS: 4 documents |
| TC-B04 | Recycling centres server read | PASS: 2 documents |
| TC-B05 | Vouchers server read | PASS: 12 documents |
| TC-B06 | MAT-001 value check | PASS: Plastic, 10 pts/kg |

Final screen: B9 catalogue probe PASSED; Probe signed out. 6/6 checks passed in this run. This is not a comprehensive rules audit, a CRUD test or proof that the main application now uses Firestore.

## Troubleshooting

- Missing CLI PATH entries for FlutterFire and Google Cloud SDK; subsequently operational.
- Initial ADC token unavailable; subsequent seed apply succeeded.
- Initial Firestore instance absent; later provisioned and listed.
- Dart VM exhausted heap during regression test; full post-integration test results outstanding.
- Web port 8765 conflict; subsequent runtime success reported.
- Probe initially returned invalid-email and configuration-not-found; later email/password sign-in passed. Exact root cause of first email error not independently established.

## Evidence and outstanding gates

- Preserve screenshots of provisioning, rule/index deployment, seed output, catalogue documents and probe result. Redact personal email and other unnecessary account identifiers in submitted report.
- Repeat seed to verify skip behavior; verify index readiness, billing and database location.
- Rerun flutter analyze and full regression tests (concurrency=1 if memory constrained); verify Android runtime.
- Confirm group decisions on username login versus email login, user/admin session UX, photo storage/billing, deletion and points reversal.
- Phase C: integrate Firebase Authentication, provision trusted admin identity, implement protected profile registration, handle auth failures and account/session lifecycle. All application client writes are currently denied; enable only tested scoped rules.
- Phases D–H: persistent repository, full CRUD, evidence storage, transactional wallet/redemption, cross-user and privilege escalation negative tests.
- Phase I: final academic report Sections 6.0, 7.1 and 7.5 based on actual implemented and tested behavior.

The main application still uses InMemoryCycloRepository. Firebase infrastructure, a catalogue and an authenticated read probe are ready; no claim of complete Task 4 implementation is made.
