# CYCLO Task 4 — Proposed Firestore logical data model (B5)

Status: Design draft, not deployed. Based on existing repository contract, model classes, Task 4 logical model and voucher redemption flow in lib/main.dart.

## Proposed core collections

| Collection | Document ID | Purpose |
|---|---|---|
| users | Firebase Auth UID | User profile; full name, username, email, creation timestamp |
| admins | Firebase Auth UID | Provisioned admin profile, display name, username and active status |
| materials | Stable material ID | Name, positive points per kg, active status, optional RM/kg and CO2/kg |
| recycling_centres | Stable centre ID | Name, address, hours, note, coordinates and accepted material IDs |
| records | Stable record ID | Owner UID, submitted material and centre IDs, weights, rate snapshots, evidence reference, status, verification, points and timestamps |
| notifications | Stable notification ID | Recipient UID, message, type, read status, creation timestamp |
| redemptions | Stable redemption ID | Owner UID, voucher identifier and snapshot, points spent, code and timestamps |

The first six entities originate from task4/DATA_MODEL.md. Redemptions are an addition proposed because the current app stores them in a local list and subtracts their point costs from earned points. Persisting records without redemption history would allow spent points to reappear after restart.

## Relationships

```mermaid
erDiagram
  USERS ||--o{ RECORDS : submits
  MATERIALS ||--o{ RECORDS : submitted_material
  MATERIALS o|--o{ RECORDS : verified_material
  RECYCLING_CENTRES ||--o{ RECORDS : receives
  ADMINS o|--o{ RECORDS : verifies
  USERS ||--o{ NOTIFICATIONS : receives
  USERS ||--o{ REDEMPTIONS : redeems
```

These are logical references between Firestore documents, not SQL-enforced foreign keys. Accepted material IDs form a logical many-to-many relationship between centres and materials. Broadcast implementation will be decided during field mapping (per-recipient delivery or shared announcement with per-user read state).

## Invariants and security

- Firebase Authentication owns credentials; do not store password fields or hashes in application collections.
- Admin role must be provisioned by a trusted administrator; never let a normal client grant itself admin rights.
- Users can access only their own private records and notifications; admin access must be enforced by rules or trusted server operations.
- Store stable IDs and rate snapshots; preserve original submission values separately from verified values.
- PENDING and REJECTED have zero awarded points and no credit; rejected records require a reason.
- Approval, credit and related notification must be atomic and retry-safe. Rules or trusted backend must enforce invariants, not only the UI.
- Available points = approved credited points minus redeemed points. Redemption must be atomic and cannot spend points twice. Whether to maintain a transactional balance as well as history is a B6/G design decision.
- Resolve edits/deletions of previously credited records after points have been spent; do not silently allow inconsistent balances.
- Store evidence in durable access-controlled storage, not an unrestricted public URL. Storage provider and billing decision remain open.
- Use Firebase timestamps and explicit validation. Preserve existing UI models via mapping where practical.

## Remaining design decisions

1. Username/email login resolution and separate user/admin session behavior.
2. Final document fields and types, access rules and indexes.
3. Voucher catalogue representation and transactional balance policy.
4. Broadcast notifications and read state.
5. Photo evidence storage and billing.
6. Group approval of backend selection.

No live collections, security rules or repository implementation were created by this design document. Final ERD and data dictionary will be updated after implementation for report sections 6.2–6.4.
