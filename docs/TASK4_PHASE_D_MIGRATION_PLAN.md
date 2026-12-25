# Task 4 — Phase D migration plan (D1)
Date: 25 December 2026
Branch: task4/database-syahmi

## Audit
CycloRepository already exposes asynchronous fetch methods and synchronous ChangeNotifier-backed cache getters. Keep existing InMemoryCycloRepository for isolated baseline tests; do not inherit its seeded state or mutation methods in the live adapter. Implement FirestoreCycloRepository directly against the contract, with explicit unsupported mutations until authorized and tested.

## Sequence
- D2: strict Firestore-to-Dart mappings, catalogue first, then identity/wallet, records, notifications and rewards.
- D3: construct adapter with authenticated UID scope, server-confirmed authorization, explicit loading/error state, cache invalidation on logout/account/role changes, stale-request guards and disposal.
- D4: server reads of materials, centres and vouchers; resolve accepted material IDs via catalogue. Use stable IDs; no fallback to demo data when reads fail.
- D5: owner UID queries (records user_id and is_deleted=false; notifications personal and null broadcast separately, own read/hidden state; redemptions user_id). Read wallet from owner document; do not derive spendable balance from cached records.
- D6: admin-only reads after server role validation. No client-granted privilege; admin identity must be UID for verification.
- D7: incrementally implement permitted writes, reference validation, atomic wallet/record/redemption operations and idempotency. Keep sensitive or unsupported mutations denied until cross-document invariants and evidence backend are proven. Coordinate security changes with Phase G; no unrestricted writes.
- D8: mapping tests, emulator authorization/query tests, server read probe, regression tests and cross-session cache tests.
- D9: closeout and handoff to Phase E UI integration. Main app remains in authentication preview until adapter is ready.

## Mapping decisions
- Firestore snake_case fields map to existing Dart properties. Use document IDs as stable identifiers; retain display labels for UI.
- Catalogue centre accepted_material_ids must resolve to known material IDs; missing or malformed data fails explicitly, not silently replaced with demo values. Preserve inactive status when mapping; active user selections filter inactive entries.
- Existing legacy models contain password fields; live mapped identities must not contain passwords, and authentication stays with FirebaseIdentityService.
- RecycleRecord currently holds evidence bytes and mutable fields; durable evidence path and immutable cache snapshots require adaptation.
- Existing UI derives points from records and stores redemptions locally. Must switch to authoritative wallet and voucher data before enabling writes.
- Status uppercase in Firestore, existing title-case UI mapping.
- Avoid accepting client-supplied ownership/verifiedBy as authority. Authenticated UID and server-enforced role determine access.

## Gates
No Firestore rules changes, deployments, live writes or main app switch at D1/D2 catalogue mapping. Phase C local security tests 20/20 passed; current Flutter regression and Android run output remain unconfirmed. Index readiness, billing/storage, group agreement on email login and reversal policy remain open. D2 catalogue mapper is the first implementation slice; remaining mappings will be added alongside scoped repository reads.
