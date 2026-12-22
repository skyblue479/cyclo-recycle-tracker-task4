# CYCLO Task 4 – Data Model

This is the logical data model for the persistence layer. It can be implemented with SQL tables or mapped to Firestore collections/documents.

## Relationships

```mermaid
erDiagram
  USERS ||--o{ RECORDS : submits
  MATERIALS ||--o{ RECORDS : classifies
  RECYCLING_CENTRES ||--o{ RECORDS : receives
  ADMINS ||--o{ RECORDS : verifies
  USERS ||--o{ NOTIFICATIONS : receives
```

## Entities and important fields

| Entity | Primary key | Important fields | Relationships |
|---|---|---|---|
| users | `user_id` | full name, username, email, password hash, created time | One user submits many records and receives many notifications. |
| materials | `material_id` | name, points per kg, active flag | One material can be referenced by many records. |
| recycling_centres | `centre_id` | name, address, hours, latitude, longitude, active flag | One centre can receive many records. |
| admins | `admin_id` | username, password hash, display name, active flag | One admin can verify many records. |
| records | `record_id` | user/material/centre IDs, weights, evidence path, status, points, verifier, timestamps | Each record belongs to one user, material and centre; optional verifier is one admin. |
| notifications | `notification_id` | optional user ID, title, message, type, read flag, timestamp | User-specific notifications reference one user; a null user ID may represent an announcement/broadcast if the chosen backend supports that model. |

## Data rules

- Passwords must be hashed by a trusted authentication layer; never store raw passwords.
- Material rates must be positive integers.
- Weights must be greater than zero.
- `status` is one of `PENDING`, `APPROVED`, `REJECTED`.
- `REJECTED` records require a non-empty reason and receive zero awarded points.
- `PENDING` records must not have awarded points credited.
- An `APPROVED` record is credited once only; keep an explicit `points_credited` guard or use an equivalent idempotency rule.
- Preserve the rate used at submission/verification time so later rate changes do not rewrite historical rewards.
- Do not store raw photo bytes in a normal SQL text column. Save the file to durable object/file storage and store its path/key/URL in the record.

## Mapping current app fields

The demo app currently stores several human-readable identifiers (e.g. username, material name, centre name) in model fields. The persistent repository must resolve them to stable database keys before writes and map keys back to display models on reads. The current model/repository mapping details are in `../docs/TASK3_INTEGRATION_GUIDE.md`.
