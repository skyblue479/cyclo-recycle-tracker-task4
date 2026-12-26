# CYCLO Task 4 — Firestore data dictionary (B6)

Status: proposed implementation contract, not deployed. Supersedes B5 where more specific. Database: cyclo-database-5cc2d, (default). Target clients: Android and web. This design adds supporting collections to the original six entities, plus redemption history. No live writes are made by this document.

## Conventions

- Collection names and document fields use snake_case. Document IDs are strings; use Firebase Auth UID for accounts, normalized username for username reservations, stable seeded IDs for catalogues, and generated IDs for records and redemptions.
- Types: string, integer, number (finite decimal), boolean, timestamp (Firestore Timestamp), array<string>, map, nullable. Fields are required unless marked optional or nullable. Use server timestamps for authoritative creation/update/verification times.
- Use uppercase PENDING, APPROVED, REJECTED in the database, map to existing title-case UI. Never persist passwords, password hashes, or service credentials in Firestore.
- Stored IDs are logical references, not SQL foreign keys. Security rules or trusted operations must validate references and field transitions.
- Minimize sensitive data and scope every cache/query to authenticated identity and role.

## 1. users/{uid}

| Field | Type | Constraints / meaning |
|---|---|---|
| full_name | string | Nonempty |
| username | string | Display username |
| username_normalized | string | Lowercase, trimmed; matches reservation |
| email | string | Account email; private profile, Firebase Auth authoritative |
| available_points | integer | Initially 0; protected transactional wallet |
| earned_points | integer | Initially 0; sum of current approved, credited, non-deleted records |
| spent_points | integer | Initially 0; sum of completed redemptions |
| last_operation_id | string/null | Transaction linkage for validation; initial null |
| created_at | timestamp | Server time |
| updated_at | timestamp | Server time |

Account UID is the document ID, not a username. Identity fields and wallet fields must have separate authorization. Normal registration cannot set a positive balance or alter role/points. Balance invariants: available_points = earned_points - spent_points, all nonnegative. The stored totals are maintained atomically, not client-recomputed on writes. Record history and redemption history enable reconciliation.

## 2. admins/{uid}

| Field | Type | Constraints |
|---|---|---|
| username | string | Display identifier |
| display_name | string | Nonempty |
| is_active | boolean | Only active provisioned admin accounts are authorized |
| created_at | timestamp | Server time |
| updated_at | timestamp | Server time |

Admin authorization comes from a trusted provisioned UID and active admin document (or equivalent custom claims), never a user-editable role flag. Normal clients cannot create or promote admin accounts. Admin provisioning requires trusted console/Admin SDK access, not demo passwords.

## 3. materials/{material_id}

| Field | Type | Constraints |
|---|---|---|
| name | string | Nonempty, case-insensitive uniqueness desired |
| points_per_kg | integer | Positive |
| is_active | boolean | Only active catalogue entries selectable for new submissions |
| rm_per_kg | number/null | Optional, nonnegative |
| co2_kg_per_kg | number/null | Optional, nonnegative |
| created_at | timestamp | Server time |
| updated_at | timestamp | Server time |

Retain stable IDs on renaming. Seed catalogue from existing baseline: Plastic 10, Paper 5, Glass 8, Metal 15. Do not replace existing live rates on repeated seed runs. Deactivation replaces destructive deletion of referenced catalogue entries; centres must retain valid accepted materials. Final duplicate-name enforcement and catalogue maintenance policy to be validated in B7.

## 4. recycling_centres/{centre_id}

| Field | Type | Constraints |
|---|---|---|
| name | string | Nonempty |
| address | string | Nonempty |
| operating_hours | string | Display text |
| note | string | Display notes |
| latitude | number/null | -90 through 90 |
| longitude | number/null | -180 through 180; both coordinates set or both null |
| accepted_material_ids | array<string> | Stable material IDs, at least one valid active material for active centres |
| is_active | boolean | Active centres selectable |
| created_at | timestamp | Server time |
| updated_at | timestamp | Server time |

Use catalogue lookups for current display labels and accepted materials. Prefer deactivation over physical removal where records reference a centre.

## 5. records/{record_id}

| Field | Type | Constraints / meaning |
|---|---|---|
| user_id | string | Auth UID; immutable owner |
| user_name_snapshot | string | Original display label |
| submitted_material_id | string | Original stable material ID |
| submitted_material_name | string | Original name snapshot |
| submitted_centre_id | string | Original stable centre ID |
| submitted_centre_name | string | Original name snapshot |
| submitted_weight_kg | number | >0 and <=1000 |
| points_per_kg_at_submission | integer | Positive rate snapshot |
| estimated_points | integer | Rounded submitted weight times rate; never credited |
| evidence_path | string/null | Null for D7.4 staged metadata; a private durable evidence reference is required before approval |
| evidence_name | string/null | Optional display filename |
| status | string | PENDING / APPROVED / REJECTED |
| verified_material_id | string/null | Selected material at verification/edit |
| verified_material_name | string/null | Verified name snapshot |
| verified_centre_id | string/null | Edited/verified centre; fallback to submitted centre |
| verified_centre_name | string/null | Verified centre snapshot |
| verified_weight_kg | number/null | >0 and <=1000 when present |
| points_per_kg_at_verification | integer/null | Positive verified rate snapshot when credited |
| awarded_points | integer | >=0; zero for pending/rejected |
| points_credited | boolean | True only when approved and not deleted |
| rejection_reason | string/null | Nonempty for rejected |
| admin_notes | string | Initially empty |
| verified_by | string/null | Trusted admin UID, not client-provided display name |
| verified_at | timestamp/null | Server time |
| is_deleted | boolean | Initially false; logical deletion preserves audit/references |
| deleted_by | string/null | Admin UID on deletion |
| deleted_at | timestamp/null | Server time on deletion |
| last_operation_id | string/null | Links wallet mutation and notification when applicable |
| created_at | timestamp | Server time |
| updated_at | timestamp | Server time |

D7.4 interim boundary: the development-only createStagedSubmission API stages metadata using null evidence_path and evidence_name. Client creation rules reject non-null evidence and keep all verification fields null. The legacy photo-based createSubmission remains disabled. Phase F must supply durable evidence and a safe attachment transition; D7.5 must deny approval of records without evidence. No fake object paths or discarded photo bytes. Do not expose this staging API in the main UI or deploy the staged rules before the integration review.

Photo upload and record creation must be coordinated; failed writes must not leave accessible orphan objects. No raw evidence in this record. Existing 10 MiB UI input limit is not a Firestore document storage policy. Photo backend remains unresolved.

Pending creation uses authenticated UID, valid catalogue references, server-authoritative rate validation and zero award. Approval uses current verified material rate (matching baseline), snapshots it, and is allowed once per pending transition. Edits to an approved record retain the previous verification rate for the same material unless explicit authorized repricing is agreed; a material change uses the newly verified material's current rate. Admin edits preserve original submission fields. Logical delete removes record from normal views, reverses credited contribution and retains an audit trail; document this deviation from the baseline physical delete. If a reversal would make the wallet negative, reject it and require resolution rather than silently erase spent rewards. This policy is proposed pending group confirmation.

D7.5 initial verification: the record ID is the operation ID and the immutable notification document ID. Approval atomically updates the record and owner's available/earned counters (spent unchanged) and creates its personal notice. Rejection atomically updates the record and creates a personal notice without any wallet change. Rules require a PENDING-to-final transition and linked before/after documents; direct wallet credits, repeated credit, incomplete batches and changes to original submission fields are denied. Prototype earned balance is bounded to 1,000,000,000 points; single verified award is bounded to 10,000,000. Rejection reason is 1–500 characters. The verified material must currently be active; the submitted centre remains unchanged. Evidence-bearing approval tests use trusted emulator fixtures only; storage attachment and real evidence verification remain Phase F dependencies. No rules deployment until integration review.

D7.6 correction/deletion: a new ADJ-<32 hex> operation ID links the record, adjustment notice and, when the credited contribution changes, the owner's wallet. Signed delta = new credited contribution minus old credited contribution. Available and earned counters change by exactly the delta; spent is unchanged. No wallet write is permitted for a zero delta. Negative balances and reusing an existing operation notice are denied. Original submission and evidence fields are immutable. Soft deletion retains the historical award/status and sets is_deleted true and points_credited false, with server deletion time and authenticated admin UID. Edits require an active compatible material and centre, retain the verified rate for a previously approved unchanged material, and otherwise use the current rate when approving. Pending/rejected corrections carry no credited award; an approval requires a pre-existing trusted evidence reference. A pending correction can be initially verified if no initial verification notice exists; after a previously finalized record is reopened, further decisions use the correction path. Admin notes max 1000 characters. Concurrent different edits use transaction retry/current-state delta (last successful edit wins); UI stale-edit confirmation remains a Phase E hardening item. Evidence upload and live deployment remain pending.

Adjustment notices add five strictly validated audit fields: previous_award (credited contribution before), new_award (credited contribution after), points_delta (signed integer), previous_status, new_status (including DELETED). These are immutable once created; they preserve financial/status changes but not a complete field-by-field version history.

## 6. notifications/{notification_id}

| Field | Type | Constraints |
|---|---|---|
| recipient_uid | string/null | Personal recipient UID or null for broadcast |
| title | string | Nonempty |
| message | string | Nonempty |
| type | string | approved, rejected, updated, status, deleted, material_rate, announcement |
| record_id | string/null | Related record, if applicable |
| operation_id | string/null | Retry-safe operation reference when applicable |
| created_by | string | Trusted admin UID for admin actions |
| created_at | timestamp | Server time |

Only authorized writers create notifications. Personal notifications readable by recipient and admin; broadcasts readable by authenticated users. Do not expose user records via broadcasts. Broadcast read/delete state cannot be a shared mutable flag.

### users/{uid}/notification_states/{notification_id}

| Field | Type | Constraints |
|---|---|---|
| is_read | boolean | Default false when no state exists |
| is_hidden | boolean | Default false; user deleting own notification hides it, not global delete |
| updated_at | timestamp | Server time |

Only owner may write own state, with strict fields. Global notification deletion is a separate authorized admin operation if required. Adapter maps this state to AppNotification.isRead. No fanout required.

## 7. redemptions/{redemption_id}

| Field | Type | Constraints |
|---|---|---|
| user_id | string | Auth UID, immutable |
| voucher_id | string | Stable voucher catalogue reference |
| voucher_name | string | Snapshot |
| merchant | string | Demo merchant snapshot |
| points_spent | integer | Positive authoritative voucher cost snapshot |
| code | string | Unique prototype redemption identifier (derive from unique doc ID or trusted generator) |
| redeemed_at | timestamp | Server time |
| expires_at | timestamp | 30-day prototype validity, validated |
| operation_id | string | Retry-safe ID, may equal redemption document ID |

Redemption is immutable for all client roles. Create redemption and debit wallet in one validated transaction. No real merchant partnership or real purchase functionality.

D7.7: the client allocates one RDM-<32 hex> operation ID per user-confirmed purchase, retained for retries. The document ID, operation_id and prototype code are identical; no merchant credential is issued. The writer reads the active voucher and wallet in a transaction and rejects stale expected prices, insufficient funds, malformed wallet counters, and ownership mismatch. Rules independently validate the catalogue cost/name/merchant, exact available debit and spent increment, unchanged earned counter, and creation of the corresponding immutable receipt. Both legs are mandatory; replay of an existing receipt cannot debit again. Same-operation recovery requires a server-confirmed receipt matching owner, voucher, cost and operation ID. Distinct IDs represent distinct purchases. The UI must retain the operation ID when the outcome is uncertain and avoid generating a new one for the same confirmed purchase (Phase E).

redeemed_at is a server timestamp; expires_at is calculated by the client at transaction time and constrained by rules to within five minutes of server commit time plus 30 days. A badly skewed client clock can cause a safe denial. Exact server-derived expiry would require a trusted writer or a revised duration-based schema. Expiry has no automatic refund; any future refund requires separate atomic authorization. This is a prototype receipt, not an externally redeemable voucher. No production deployment performed.

## 8. vouchers/{voucher_id}

| Field | Type | Constraints |
|---|---|---|
| name | string | Nonempty |
| merchant | string | Demo merchant label |
| category | string | Existing UI categories |
| description | string | Display content |
| terms | string | Prototype-only terms |
| points_cost | integer | Positive; authoritative cost |
| is_active | boolean | Only active vouchers redeemable |
| created_at | timestamp | Server time |
| updated_at | timestamp | Server time |

Seed the existing 12 demo vouchers from main.dart. UI icons/colors may remain presentation-only. Catalogue writes restricted to trusted admins.

## 9. usernames/{normalized_username}

| Field | Type | Constraints |
|---|---|---|
| user_id | string | Auth UID, immutable reservation owner |
| created_at | timestamp | Server time |

Normalize and validate username format; reserve exactly one document per normalized name in a transaction/batch coupled to user profile creation. Do not store email or password in reservation documents. Do not make this collection generally listable. Rules must prevent someone reserving a username without a matching profile or changing someone else's reservation. Firebase Auth account creation and Firestore profile creation are separate services; handle profile initialization failures and retry/cleanup explicitly.

## Dart model mapping

| Existing model | Storage adaptation |
|---|---|
| CycloUser | Add UID and stop retaining passwords; Auth handles sign-in |
| AdminAccount | Add UID; credentials not part of persistent admin model |
| MaterialItem | id = document ID; map snake_case fields and optional environmental rates |
| CollectionPoint | id = document ID; map accepted material IDs to display names |
| RecycleRecord | id = document ID; userId = Auth UID; original/verified material and centre IDs map to display labels; map status, points, timestamps; retrieve evidence separately |
| AppNotification | recipient UID or broadcast marker, merge own read/hidden state |
| RedemptionRecord (currently in main.dart) | Move into model/repository; map voucher snapshots and timestamps |

Repository cache must be scoped to active account, clear on logout/session switches, and notify listeners only with authorized data. Existing synchronous admin auth needs an asynchronous replacement.

## Identity and transaction decisions

Recommended initial login path is Firebase email/password for both user and admin, retaining username as a display identifier and unique profile field. The report specifies username login, so email-only login is a proposed UX/requirement change, not a completed feature. If username login must be retained, design a secure resolver in Phase C without exposing email addresses publicly. Do not emulate admin access by a client flag. For initial implementation use explicit authenticated account switching between user/admin; reauthenticate as needed. Maintaining two concurrent sessions is an alternative requiring separately scoped Firebase Auth/Firestore clients.

Wallet operations:
- Approve: read pending record, authoritative rate and wallet; set award, credit and verified fields, add delta to earned/available, write deterministic notification.
- Edit/delete: delta = new credited award minus old credited award; reject if available would become negative; update record, wallet and notifications atomically.
- Redeem: read active voucher and wallet; require enough balance; debit available, increase spent and create immutable redemption atomically.
- Every operation must have a stable unique ID, reject duplicate mutation, and validate cross-document updates using Security Rules where expressible (including getAfter), or a trusted backend. Exact rule implementation must be tested; if client rules cannot enforce invariants, disable the affected write path until trusted implementation is available. Do not deploy allow-all rules.

## B7 query/index candidates

- records: user_id + is_deleted + created_at descending; is_deleted + status + created_at descending; add material filter index when required.
- notifications: recipient_uid + created_at descending; query personal and broadcast separately, merge with local read states.
- redemptions: user_id + redeemed_at descending.
- materials and centres: is_active + name if ordered filtered queries require composite indexes.
- Query constraints must match rules. Indexes are candidates, finalized against actual implementation.

## Outstanding gates

- Confirm Email/Password provider and group backend approval.
- Decide photo storage provider and billing before persistent submission implementation.
- Confirm username login and account switching UX, logical deletion and repricing policies with group.
- Confirm rules-compatible transactional balance design; test unauthorized reads/writes, duplicate requests, and concurrent redemptions.
- Verify final static analysis, regression tests and Android runtime.

No rules deployed, collections seeded or application source modified in B6. This document is an implementation specification and draft source for report sections 6.2–6.4 and 7.5, not evidence of completed database behavior.
