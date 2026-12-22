# CYCLO – Recycle Points Tracker

Flutter project for **ISB26603 Mobile and Ubiquitous Computing**, UniKL MIIT. The app supports **SDG 12: Responsible Consumption and Production**.

This repository contains the existing CYCLO User Module (Task 2) and Admin Module (Task 3), plus the handoff materials for **Task 4 – Database & System Integration (Syahmi)**.

## Team ownership

| Work | Owner | Scope |
|---|---|---|
| Task 2 – User Module | Dania | User screens and user-side recycling workflow |
| Task 3 – Admin Module | Syafiq | Admin screens, submission verification, centres, materials and in-app notifications |
| Task 4 – Database & System Integration | Syahmi | Persistent database, data mapping, CRUD integration, migrations, and database tests |

**Important:** Task 4 should integrate with the existing app, not replace or redesign the User and Admin modules. Review `task4/README.md` before making changes.

## Run the existing project

1. Install Flutter and confirm `flutter doctor` succeeds.
2. Open this repository folder (the folder containing `pubspec.yaml`) in VS Code.
3. Run `flutter pub get`.
4. Run `flutter test`.
5. Run `flutter run -d chrome` for web or `flutter run` for an available mobile device/emulator.

## Current architecture

- `lib/main.dart` – existing User Module and app wiring.
- `lib/admin/` – Task 3 Admin Module screens.
- `lib/models/` – shared app models.
- `lib/services/cyclo_repository.dart` – repository contract used by the UI.
- `lib/services/in_memory_cyclo_repository.dart` – current demo implementation (not persistent).
- `task4/` – database schema reference, mapping notes and implementation checklist for Syahmi.

## Current demo workflow

1. Register or sign in as a normal user.
2. Open **Recycle → Submit Your Recycling**.
3. Select a centre and material, enter a weight, attach photo evidence and submit.
4. Open **Profile → Open Admin Portal**.
5. Use the demo admin credentials documented in the source README (coursework prototype only).
6. Review the pending record and approve or reject it.
7. Return to the user area and check Rewards, History and notifications.

## Current storage limitation

The project currently uses `InMemoryCycloRepository`. Data, account information, photos, submissions and notifications are lost when the app process restarts. **Do not describe Task 4 as complete until Syahmi has integrated and tested persistent storage.**

## Task 4 starting point

Start here: [`task4/README.md`](task4/README.md).

The existing `CycloRepository` contract should be preserved where possible. Syahmi should implement a persistent adapter and change the app's repository composition/wiring only where required. The database must not store raw passwords. Uploaded images should be saved to durable file/object storage; store the resulting path or URL in the database.

## Validation commands

```bash
flutter pub get
dart format lib test
flutter analyze
flutter test
flutter run -d chrome
```

Also test on the target Android/iOS device or emulator used for the course demonstration. Record the actual command output in the Task 4 report; do not claim checks passed unless they were run.
