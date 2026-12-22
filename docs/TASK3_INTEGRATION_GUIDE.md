# Task 3 Integration Guide – Syahmi (Task 4)

## Current hand-off architecture

The User Module and Admin Module share one `CycloRepository` instance created by `CycloApp`. A newly registered or logged-in User Module account is also upserted through the repository, so new recycling records can reference a matching `users` row. Seed identities are included for the sample Admin records; they are demonstration data, not User Module login accounts. `MainNavigation` listens to repository changes so user Home, Rewards, History, Locations and the submission dropdown refresh together.

## Suggested relational schema

### `users`

| Column | Type | Notes |
|---|---|---|
| `user_id` | TEXT / UUID | Primary key |
| `full_name` | VARCHAR(150) | Required |
| `username` | VARCHAR(80) | Unique |
| `email` | VARCHAR(255) | Unique |
| `password_hash` | VARCHAR(255) | Never store the raw password |
| `created_at` | DATETIME | Account creation time |

### `materials`

| Column | Type | Notes |
|---|---|---|
| `material_id` | TEXT / UUID | Primary key |
| `name` | VARCHAR(80) | Unique material name |
| `points_per_kg` | INTEGER | Must be greater than zero |
| `rm_per_kg` | DECIMAL(10,2) | Nullable; not currently calculated by the User Module |
| `co2_kg_per_kg` | DECIMAL(10,4) | Nullable; not currently calculated by the User Module |
| `is_active` | BOOLEAN | Soft-disable rather than remove if referenced |

### `recycling_centres`

| Column | Type | Notes |
|---|---|---|
| `centre_id` | TEXT / UUID | Primary key |
| `name` | VARCHAR(180) | Required |
| `address` | TEXT | Required |
| `operating_hours` | TEXT | Optional |
| `notes` | TEXT | Optional |
| `latitude` | DECIMAL(10,7) | Nullable, range −90 to 90 |
| `longitude` | DECIMAL(10,7) | Nullable, range −180 to 180 |
| `accepted_materials` | JSON / relation | Material IDs or names accepted by centre |
| `is_active` | BOOLEAN | Avoid deleting centres referenced by records |

### `admins`

| Column | Type | Notes |
|---|---|---|
| `admin_id` | TEXT / UUID | Primary key |
| `username` | VARCHAR(80) | Unique |
| `password_hash` | VARCHAR(255) | Store a password hash only |
| `display_name` | VARCHAR(150) | Audit display name |
| `is_active` | BOOLEAN | Account state |

### `records`

| Column | Type | Notes |
|---|---|---|
| `record_id` | TEXT / UUID | Primary key |
| `user_id` | TEXT / UUID | FK → `users.user_id` |
| `material_id` | TEXT / UUID | FK → `materials.material_id` |
| `centre_id` | TEXT / UUID | FK → `recycling_centres.centre_id` |
| `photo_path` | TEXT | Storage key/URL; use object storage for image bytes |
| `submitted_weight_kg` | DECIMAL(10,3) | Preserve original submitted weight |
| `verified_weight_kg` | DECIMAL(10,3) | Nullable until verified |
| `estimated_points` | INTEGER | Captured using rate at submission time |
| `awarded_points` | INTEGER | Final approved points; zero until approval |
| `status` | VARCHAR(24) | `PENDING`, `APPROVED`, `REJECTED` |
| `rejection_reason` | TEXT | Required when rejected |
| `admin_notes` | TEXT | Optional internal note |
| `verified_by` | TEXT / UUID | FK → `admins.admin_id`, nullable |
| `verified_at` | DATETIME | Nullable until admin action |
| `points_credited` | BOOLEAN | False by default; guards repeat credit |
| `created_at` | DATETIME | Submission timestamp |
| `updated_at` | DATETIME | Last modification timestamp |

### `notifications`

| Column | Type | Notes |
|---|---|---|
| `notification_id` | TEXT / UUID | Primary key |
| `user_id` | TEXT / UUID / NULL | FK → users; NULL or broadcast relation for all users |
| `title` | VARCHAR(180) | Required |
| `message` | TEXT | Required |
| `type` | VARCHAR(40) | approved, rejected, updated, deleted, material_rate, announcement |
| `is_read` | BOOLEAN | Defaults false |
| `created_at` | DATETIME | Timestamp |

**Foreign keys:** `records.user_id → users.user_id`; `records.material_id → materials.material_id`; `records.centre_id → recycling_centres.centre_id`; `records.verified_by → admins.admin_id`; and `notifications.user_id → users.user_id` for user-specific notifications. Define suitable `ON DELETE RESTRICT` rules for materials/centres/users referenced by records.

### Mapping the current Dart model to database foreign keys

The present demo model uses display keys in several places: `RecycleRecord.userId` is the user's username; `material` / `verifiedMaterial` contain material names; `collectionPoint` contains the centre name; and `verifiedBy` currently contains the admin display name. When Syahmi implements the database adapter, resolve those values to `users.user_id`, `materials.material_id`, `recycling_centres.centre_id`, and `admins.admin_id` before writing. Do not store a display name in a foreign-key column. The current `CycloUser` and `AdminAccount` objects keep prototype passwords in memory only; the database must persist password hashes, never raw passwords. Store uploaded `Uint8List` evidence in file/object storage and put its storage key in `records.photo_path`.

## Repository methods to preserve

The current interface in `lib/services/cyclo_repository.dart` defines:

- Async reads: `fetchUsers()`, `fetchAdmins()`, `fetchRecords()`, `fetchRecordsForUser(userId)`, `fetchRecordById(id)`, `fetchCentres()`, `fetchMaterials()`, `fetchNotifications()`, `fetchMaterialByName(name)`
- Users: `users`, `createUser(user)`, `updateUser(user)`, `deleteUser(username)`
- `admins`, `createAdmin(admin)`, `updateAdmin(admin)`, `deleteAdmin(username)`, `authenticateAdmin(username, password)`
- `records`, `recordsForUser(userId)`, `recordById(recordId)`
- `createSubmission(...)`
- `approveSubmission(...)`, `rejectSubmission(...)`, `updateSubmission(...)`, `deleteSubmission(...)`
- `centres`, `createCentre(...)`, `updateCentre(...)`, `deleteCentre(...)`
- `materials`, `createMaterial(...)`, `updateMaterial(...)`, `deleteMaterial(...)`
- `notifications`, `notificationsForUser(userId)`, `sendAnnouncement(...)`, `markNotificationRead(...)`, `deleteNotification(...)`
The synchronous collection getters are reactive in-memory cache snapshots; the interface also exposes asynchronous `fetch...` read methods for database adapters. Keep the cache refreshed and call `notifyListeners()` after successful database writes so the current screens rebuild. All database methods should validate foreign keys, handle database errors and return readable exceptions/results for the UI. The current demo user flow still uses an in-memory account map for login credentials; the registration callback writes the corresponding user record to `CycloRepository`. For database integration, replace that authentication map with the `users` table and store only password hashes.

## Critical atomic approve-and-credit transaction

Approval and point crediting must occur in one database transaction. Do not update the user balance in one request and the record status in another. A safe transaction should:

1. Begin transaction.
2. Read the record and material rate under a row lock where supported.
3. Confirm record status is `PENDING` and `points_credited = false`.
4. Validate verified weight and material.
5. Calculate `awarded_points = ROUND(verified_weight_kg × points_per_kg)`.
6. Update record status, verified weight, awarded points, `verified_by`, `verified_at`, and `points_credited = true`.
7. If storing a denormalised user balance, increment that balance inside the same transaction only after the conditional update affected exactly one row.
8. Insert the approval notification in the same transaction.
9. Commit. Roll back all changes on any failure.

Use a conditional update such as `UPDATE records SET ... points_credited = TRUE WHERE record_id = ? AND status = 'PENDING' AND points_credited = FALSE` and require exactly one affected row. If the affected-row count is zero, reject the operation as already processed or no longer pending. This is the double-credit protection.

For edit/rejection/deletion of an already approved record, reverse or adjust the prior contribution in the same transaction. The current demo avoids a separate balance column: available points are derived from approved records where `points_credited = true`, so changing/deleting one record changes only that record's contribution.

## CRUD coverage summary for Report 7.5

| Entity | Create | Read | Update | Delete | Current demo surface |
|---|---|---|---|---|---|
| Users | User registration / `createUser` | `users` getter / `recordsForUser` | `updateUser` during login upsert | `deleteUser` (blocked while records exist) | User sign-up and repository methods; no admin user-management screen |
| Admins | `createAdmin` | `admins` getter / `authenticateAdmin` | `updateAdmin` | `deleteAdmin` (keeps at least one admin) | Demo admin login and repository methods; no admin-account management screen |
| Records | User submission / `createSubmission` | Admin list and User History | Admin verification / `updateSubmission` | Admin Edit Record / `deleteSubmission` | Complete Admin and User workflows |
| Recycling centres | Admin Add Centre / `createCentre` | Admin list, User Locations and submission dropdown | Admin Edit Centre / `updateCentre` | Admin Delete Centre / `deleteCentre` | Complete Admin and User workflows |
| Materials | Admin Add Material / `createMaterial` | Admin rates and User submission form | Admin Edit Rate / `updateMaterial` | Admin Delete Material / `deleteMaterial` (blocked while referenced) | Complete Admin and User workflows |
| Notifications | Automated events / `sendAnnouncement` | Admin list and User Home | `markNotificationRead` | Admin notification menu / `deleteNotification` | Complete in-app notification workflow |

The users/admins CRUD methods are present in the repository contract for Task 4 integration, but this Admin prototype does not add separate user- or admin-account management screens. This distinction should be preserved in the Task 7.5 report rather than claiming screens that are not implemented.

## Seed data and identifiers

The in-memory repository seeds four sample users (`demo-aina`, `demo-hafiz`, `demo-sara`, `demo-amir`), two centres, the original four material rates, one admin and four recycling records (two pending, one approved and one rejected). Seed-user passwords are non-login placeholders. New registrations are inserted into the same repository before the User Module opens.

## Current prototype behaviour to preserve

- Rates: Plastic 10, Paper 5, Glass 8, Metal 15 points/kg.
- Formula: `round(weightKg * pointsPerKg)`.
- New submissions start as `PENDING`; estimated points are not credited.
- Approved points are added once and include `verified_by` and `verified_at`.
- Rejected records retain a reason and have zero awarded points.
- Photo uploads are currently held as `Uint8List` in memory; persist them to file/object storage and save the resulting storage key in `photo_path`.
- Demo records and demo admin credentials are for coursework testing only.
