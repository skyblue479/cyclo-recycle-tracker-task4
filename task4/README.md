# Task 4 – Database & System Integration (Syahmi)

## Goal

Replace the demo in-memory data layer with persistent storage and integrate it with the existing CYCLO User Module (Task 2) and Admin Module (Task 3).

**Do not rebuild the UI modules.** The existing screens already use the `CycloRepository` contract. Keep the method signatures and current behaviour stable where possible, and implement a persistent repository adapter behind that contract.

## Existing files to inspect first

1. `pubspec.yaml` – current dependencies and supported SDK range.
2. `lib/services/cyclo_repository.dart` – the repository contract to preserve.
3. `lib/services/in_memory_cyclo_repository.dart` – demo implementation and seed data.
4. `lib/models/user.dart`
5. `lib/models/admin_account.dart`
6. `lib/models/material_item.dart`
7. `lib/models/collection_point.dart`
8. `lib/models/recycle_record.dart`
9. `lib/models/app_notification.dart`
10. `lib/main.dart` – current repository creation and dependency wiring.

Read `docs/TASK3_INTEGRATION_GUIDE.md` too. It documents model mapping and the critical approval/point-credit transaction.

## Backend choice (agree with the group before coding)

The app is expected to work on mobile and web. Choose one persistence design and document the reason:

- **Firebase Authentication + Cloud Firestore + Firebase Storage:** a practical cross-platform option for Android and web. Use Firestore transactions/batched writes for approval updates and Storage for evidence images. Document collections and logical relationships clearly.
- **SQLite:** suitable for a local/offline Android/iOS app. The starter relational schema is in `schema_sqlite.sql`. Plain `sqflite` does not automatically provide the same web support; verify and implement a compatible web strategy before promising web persistence.
- **MySQL or another server database:** use a secure backend/API between Flutter and the database. Do not connect a mobile/web client directly to a database with embedded credentials.

The SQL file is a schema reference and a deliverable aid; it is not an integrated runtime database yet. Do not claim Task 4 is implemented just because the schema file exists.

## Required entities

At minimum, implement and document these related entities:

- `users`
- `materials`
- `recycling_centres`
- `admins`
- `records`
- `notifications`

Use primary keys and foreign keys (or explicit document references for Firestore). See `schema_sqlite.sql` and `DATA_MODEL.md`.

## Required integration behaviour

1. User registration creates a persistent user record.
2. User login uses the selected secure authentication mechanism; never persist plaintext passwords.
3. User submission creates a `PENDING` recycling record and persists its evidence image to durable storage.
4. Admin reads all submissions and can filter by status.
5. Admin approval updates the record, verifier, timestamp and awarded points exactly once.
6. Admin rejection saves a required reason and awards zero points.
7. User Rewards and History read the persisted approved points and record statuses.
8. User and Admin see notifications that survive app restarts.
9. Centre and material create/read/update/delete operations persist and are reflected in the existing User/Admin screens.
10. Data remains available after closing and reopening the app and, where applicable, signing in on another supported device/browser.

## Critical: prevent double-crediting points

Approval and point crediting must be atomic. In one database transaction:

- Read the record and confirm it is `PENDING` and `points_credited = false`.
- Validate verified weight and material.
- Calculate `round(verified_weight_kg × points_per_kg)`.
- Set status to `APPROVED`, save verifier/time/weight/awarded points and set `points_credited = true`.
- Create the user notification in the same transaction/batch where supported.
- Commit only if exactly one pending record was updated. A second approval attempt must not credit points again.

When an already-approved record is edited, rejected or deleted, adjust/reverse its points safely in the same transaction. The current demo derives user points from approved credited records; retaining that model avoids a separate balance that can drift.

## Integration contract

Keep `lib/services/cyclo_repository.dart` as the UI-facing contract unless the group agrees on a coordinated change. A suggested file layout:

```text
lib/
  services/
    cyclo_repository.dart                 # existing interface
    in_memory_cyclo_repository.dart       # keep for tests/demo if useful
    persistent_cyclo_repository.dart      # Syahmi's implementation
    database/                              # connection, migrations, serializers
```

The existing interface contains async reads (`fetchUsers`, `fetchAdmins`, `fetchRecords`, `fetchRecordsForUser`, `fetchRecordById`, `fetchCentres`, `fetchMaterials`, `fetchNotifications`, `fetchMaterialByName`) and CRUD methods for users, admins, submissions, centres, materials and notifications. Review the exact interface before implementing; do not silently omit methods used by existing screens.

The current demo model stores display values such as usernames and material/centre names in several fields. Map those values to persistent primary keys at the repository boundary. Never put display names into foreign-key columns.

## Acceptance checklist

- [ ] Backend decision and reason documented (mobile + web impact addressed).
- [ ] At least 2–4 related tables/collections documented with keys and relationships.
- [ ] Persistent database configured for the target platform(s).
- [ ] User Create and Read verified.
- [ ] Record Create and Read verified.
- [ ] Record Update verified (including admin approval/rejection).
- [ ] Record Delete verified, with safe handling of approved points and references.
- [ ] Centre and material CRUD verified.
- [ ] Photo evidence survives app restart (durable storage path/URL stored).
- [ ] Notifications survive app restart.
- [ ] Approval/points transaction prevents duplicate credit.
- [ ] Data survives application restart.
- [ ] Existing User and Admin screens still work without regressions.
- [ ] `flutter analyze` output recorded and issues addressed/explained.
- [ ] `flutter test` passes, including repository/database tests.
- [ ] Android build/run tested.
- [ ] Web build/run tested if web is a required demonstration target.
- [ ] Screenshots captured for Create, Read, Update and Delete, including success and error states.

## Suggested Git workflow

1. Create a branch named `task4/database-syahmi`.
2. Commit only Task 4 database/service/configuration changes and necessary minimal app wiring.
3. Do not replace `lib/main.dart`, `lib/admin/` or shared models wholesale.
4. Open a pull request against `main` and describe files changed, migration steps, platform support, test results and screenshots.
5. Syafiq/Dania review the integration against existing workflows before merging.

## Evidence to provide for the report

- ER diagram or Firestore collection relationship diagram.
- Table/collection definitions, key constraints and field types.
- Database setup/configuration screenshots.
- Code excerpts showing each CRUD operation.
- Screenshots for successful Create/Read/Update/Delete and at least one validation/error case.
- Evidence that approved points are credited once only.
- Evidence that records and photos remain after app restart.
- Test results and exact platform(s) tested.
