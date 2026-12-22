# Security notes

This is a student coursework prototype, not a production service.

- The current demo includes an in-memory admin credential for local demonstration. Do not deploy it publicly or reuse it for a real account.
- Do not commit real user data, passwords, Firebase service-account files, keystores, API keys or environment secrets.
- Persist password hashes only, or use a managed authentication provider.
- Enforce authorization on the trusted backend/database rules, not only in Flutter widgets.
- Store evidence photos in controlled file/object storage and keep only a storage key/URL in the record.
- Apply transaction/idempotency protection to approval and reward points.
- Use private repository visibility for team coursework unless the group has deliberately reviewed the source for public release.
