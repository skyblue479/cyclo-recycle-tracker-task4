# Task 4 — Phase A: Environment and Baseline

Date: 25 December 2026  
Status: Web prototype baseline established; final analysis and Android runtime evidence pending.

## Scope and provenance

The initial fork matched upstream main at `22264fcc2feec06a63a1036422cc8bac24211771`. Work is isolated to `task4/database-syahmi`. The application still uses `InMemoryCycloRepository`; no persistent backend has been implemented. Command results below were reported by the developer from the Windows development machine, not run by the GitHub connector.

## Environment

| Component | Result |
|---|---|
| Flutter | 3.47.7 stable |
| Dart | 3.13.5; meets pubspec SDK constraint |
| Windows | Windows 11 |
| Android SDK | 36.0.0; licenses accepted |
| Android emulator | Medium_Phone_API_36 available; runtime not yet verified |
| Chrome | Available; application subsequently launched on localhost:8765 |
| Visual Studio | Not installed; native Windows desktop build is out of current scope |
| Dependencies | flutter pub get succeeded after enabling Windows Developer Mode |
| Git | Fork, push permission and development branch verified |

## Automated baseline

| Check | Initial result | Latest evidence |
|---|---|---|
| Static analysis | 1 error: missing Size import in widget test | Final flutter analyze output not supplied |
| Repository tests | 10/10 passed | 10/10 passed |
| Widget tests | Compilation blocked; after import fix 2/3 passed | 3/3 passed |
| Full test suite | 10 passed; widget test file failed to load | 13/13 passed; 0 failed |
| Formatting check | 14 of 20 files would change | Deferred; no mass formatting performed |

Latest reported command: `flutter test --reporter expanded`; output ended with `00:02 +13: All tests passed!`. Tests establish behavior only for covered scenarios, not exhaustive correctness or security.

## Baseline remediation

| ID | Finding | Change / status |
|---|---|---|
| BUG-001 | Missing Size import in test/widget_test.dart | Import dart:ui show Size; commit 6fce498390eb6412af3ec8ea7a5ebc5d72043282; verified by tests |
| BUG-002 | Extended NavigationRail conflicts with labelType.all on wide layouts | Conditional label type in lib/main.dart; commit de031c8d4f58daaa664820280f0085969c9ba54f; verified by widget test and visible desktop dashboard |
| QA-001 | Formatting deviations in 14 files | Deferred to avoid unrelated changes |
| ENV-001 | Web server socket binding error 10013 on port 8080 | Subsequent browser launch succeeded on port 8765; exact root cause not established |
| ENV-002 | Access denied deleting generated MaterialIcons-Regular.otf | Subsequent browser launch succeeded; exact cause and permanent resolution not established |

Dependency resolution changed pubspec.lock and generated platform plugin files locally. Review before committing; no such changes were committed by the connector.

## Manual functional verification

| Checkpoint | Evidence |
|---|---|
| A6 — Web runtime | Developer reported successful browser launch; screenshot showed authenticated Home dashboard and extended navigation rail |
| A7 — User module | Developer reported all A7 checks functioning (navigation, submission/history and dashboard) |
| A8 — Admin and integration | Developer reported all A8 checks functioning (admin navigation, verification, user synchronization, CRUD and restart limitation checklist) |

Individual manual results, screenshots and exact CRUD inputs/outputs were not supplied for A7/A8. These rows represent developer-reported checklist completion, not independent execution or detailed evidence. Android runtime remains unverified.

## Known limitations before Task 4

- Users, credentials, submissions, evidence, notifications and other prototype state are held in memory; restart persistence is not implemented.
- Prototype authentication and authorization are not suitable for production or real user data.
- The persistent adapter must preserve the repository contract and existing workflows, enforce access control, and prevent duplicate point credit atomically.
- Backend selection requires group agreement and must address Android and web support.

## Outstanding closeout

- [ ] Record final `flutter analyze` output after remediation.
- [ ] Launch on Android emulator and verify basic sign-in/navigation; capture runtime evidence.
- [ ] Review local lockfile/generated file changes and preserve reproducible dependency configuration.
- [ ] Attach detailed manual evidence if required by the coursework.

Phase B can begin with backend evaluation and design; persistent implementation is not yet started.
