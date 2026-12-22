# Task 4 – Implementation and Evidence Checklist

Use this as the pull-request and report evidence checklist. Mark an item complete only after it has been implemented and tested.

## Design and setup
- [ ] Group agreed on backend (Firebase / SQLite / MySQL + API) and documented the mobile + web support decision.
- [ ] ER diagram or collection relationship diagram added to the report.
- [ ] Field types, primary keys, foreign keys/references and constraints documented.
- [ ] Database configuration contains no committed private keys, service account files, passwords or API secrets.

## CRUD verification
- [ ] Create user: valid registration persists.
- [ ] Read user: correct user is loaded after sign-in/restart.
- [ ] Create record: submission persists as `PENDING` with evidence reference.
- [ ] Read records: Admin sees all records; user sees only their own records.
- [ ] Update record: Admin edit, approve and reject operations persist correctly.
- [ ] Delete record: record removal follows the chosen audit/soft-delete policy and approved points remain consistent.
- [ ] Centre CRUD persists and updates the User Locations/centre selector.
- [ ] Material CRUD persists and affects subsequent points calculations.
- [ ] Notifications persist and read/unread state survives restart.

## Security and integrity
- [ ] Raw passwords are not written to the database.
- [ ] User data access is scoped to the authenticated user.
- [ ] Only an authorized admin can list all submissions or approve/reject them.
- [ ] Approval is transactional/idempotent and cannot credit points twice.
- [ ] Re-editing, reversing or deleting an approved record adjusts derived points safely.
- [ ] Database rules/API validates all inputs; client-side validation alone is not treated as security.
- [ ] Uploaded image files use durable storage with size/type validation and access rules.

## Runtime and regression tests
- [ ] Close/reopen app: users, records, materials, centres and notifications remain.
- [ ] Test login with valid and invalid credentials.
- [ ] Test duplicate approval: the second attempt is rejected and no extra points are awarded.
- [ ] Test rejection: reason is required and points remain zero.
- [ ] Test network/database failure: user sees a useful error and app does not show false success.
- [ ] Existing User Module tests pass.
- [ ] Existing Admin Module tests pass.
- [ ] New repository/database tests pass.
- [ ] `flutter analyze` result recorded.
- [ ] Android run/build checked.
- [ ] Web run/build checked where web is in scope.

## Screenshots/evidence for submission
- [ ] Database tables/collections and relationships.
- [ ] Successful Create screenshot/output.
- [ ] Successful Read screenshot/output.
- [ ] Successful Update screenshot/output.
- [ ] Successful Delete screenshot/output.
- [ ] Error/validation screenshot.
- [ ] Evidence of point-credit guard / transaction code.
- [ ] Data persistence after app restart.
- [ ] Test results and platform names/versions.
