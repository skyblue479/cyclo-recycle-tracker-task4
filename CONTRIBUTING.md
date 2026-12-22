# Contributing to CYCLO

1. Pull the latest `main` before starting.
2. Create a task-specific branch. For Task 4 use `task4/database-syahmi`.
3. Keep User Module and Admin Module behaviour intact. Avoid broad rewrites of `lib/main.dart` and `lib/admin/`.
4. Keep persistence code behind `CycloRepository` where possible.
5. Add tests for every database operation and transaction-sensitive workflow.
6. Run `dart format lib test`, `flutter analyze` and `flutter test` before opening a pull request.
7. In the pull request, list files changed, migration/setup steps, Android/web support, tests run, screenshots and known limitations.
8. Never commit `.env` files, Firebase service account JSON, signing keys, passwords or real user data.
