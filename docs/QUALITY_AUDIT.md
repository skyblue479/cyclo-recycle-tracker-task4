# CYCLO quality update

This update modernizes the existing coursework prototype for compact/mobile and wide/web layouts while preserving the User and Admin modules.

## Changes made

- Migrated Material widget imports to Flutter's standalone `material_ui` package.
- Replaced deprecated `DropdownButtonFormField.value` constructor arguments with `initialValue`.
- Replaced repeated underscore callback parameter names with Dart wildcard `_` parameters.
- Removed the Admin login/dashboard circular import. Logging out now closes the Admin route stack and returns to the main app.
- Added a desktop navigation rail at wide viewports; compact viewports retain bottom navigation.
- Added maximum content widths to the user and Admin areas for large displays.
- Enabled Flutter web semantics at startup and added responsive viewport/theme metadata.
- Added a 10 MB photo-evidence limit at the UI and repository boundaries, with feedback for oversized images.
- Prevented duplicate sign-in and recycling-submission taps while requests are processing.
- Added tests for repository-backed sign-in, wide-screen navigation, and rejection of empty evidence.

## Validation performed in this environment

- YAML and web manifest JSON parse successfully.
- All Dart source and test files passed a bracket/delimiter consistency scan.
- All old `package:flutter/material.dart` app imports were removed.
- All `DropdownButtonFormField` constructor calls use `initialValue` rather than the deprecated `value` argument.
- No repeated multi-underscore callback identifiers remain.
- All PWA icon paths referenced by `web/manifest.json` exist.

The Flutter and Dart command-line SDKs were not available in the packaging environment. Therefore `flutter pub get`, `dart format`, `flutter analyze`, `flutter test`, Android/iOS builds and `flutter build web` have not been run on this updated archive. Run them on the development machine before submitting or releasing it.

## Remaining production work

This is still a coursework prototype using `InMemoryCycloRepository`. Accounts (including passwords), admin credentials, recycling records, photo bytes, rewards and notifications are held in process memory. They reset when the app restarts. The demo Admin account is `admin` / `admin123`. Do not deploy this build publicly or store real personal data until it uses backend authentication, password hashing, server-side role checks, persistent database and file storage, upload content validation, and audit logging. Web and physical-device testing is also required for camera, location, permissions, accessibility and layout behavior.
