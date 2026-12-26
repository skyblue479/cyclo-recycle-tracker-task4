import 'dart:async';

import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:cyclo_recycle_tracker/services/integration_session_gate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'firestore_user_profile_test.dart' show FakeUserSource;

class FakeGateAdminSource extends FakeUserSource
    implements FirestoreAdminRoleSource {
  bool active = true;
  final roles = StreamController<bool>.broadcast(sync: true);

  @override
  Future<bool> readActiveAdminRole(String uid) async =>
      uid == currentUid && active;

  @override
  Stream<bool> watchActiveAdminRole(String uid) => roles.stream;

  void revoke() {
    active = false;
    roles.add(false);
  }
}

void main() {
  late FakeGateAdminSource source;
  late List<FirestoreCycloRepository> repositories;
  late int logouts;

  setUp(() {
    source = FakeGateAdminSource();
    repositories = [];
    logouts = 0;
  });

  FirestoreCycloRepository factory(String uid, bool adminScope) {
    final repo = FirestoreCycloRepository.withSource(source, adminScope: adminScope);
    repositories.add(repo);
    return repo;
  }

  Widget page({bool admin = false, String uid = 'alice', Key? key}) =>
      MaterialApp(home: IntegrationSessionGate(
        key: key, uid: uid, adminScope: admin, factory: factory,
        onLogout: () async { logouts++; },
      ));

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await source.changes.close();
    await source.roles.close();
  }

  testWidgets('E1-09 loading frame uses the application Material localization', (tester) async {
    final gate = Completer<void>();
    source.gate = gate;
    await tester.pumpWidget(page());
    expect(find.text('Verifying repository session...'), findsOneWidget);
    expect(tester.takeException(), isNull);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('E1 SESSION READY'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await cleanup(tester);
  });

  testWidgets('E1-01 user gate loads authoritative profile and catalogue', (tester) async {
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('E1 SESSION READY'), findsOneWidget);
    expect(find.text('Scope: USER'), findsOneWidget);
    expect(find.text('Profile: alice'), findsOneWidget);
    expect(find.text('Available points: 70'), findsOneWidget);
    expect(repositories, hasLength(1));
    await cleanup(tester);
    expect(repositories.single.sessionActive, isFalse);
  });

  testWidgets('E1-02 failed read hides data and retry replaces repository', (tester) async {
    source.failure = StateError('Network failure');
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('Repository could not be verified. No demo data displayed.'), findsOneWidget);
    expect(find.text('Available points: 70'), findsNothing);
    source.failure = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(repositories, hasLength(2));
    expect(repositories.first.sessionActive, isFalse);
    expect(find.text('E1 SESSION READY'), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('E1-03 user logout invalidates and hides loaded data', (tester) async {
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    source.logout();
    await tester.pumpAndSettle();
    expect(find.text('Session ended. Protected data cleared.'), findsOneWidget);
    expect(find.text('Available points: 70'), findsNothing);
    await cleanup(tester);
  });

  testWidgets('E1-04 active admin scope loads without user wallet', (tester) async {
    await tester.pumpWidget(page(admin: true));
    await tester.pumpAndSettle();
    expect(find.text('Scope: ADMIN'), findsOneWidget);
    expect(find.text('E1 SESSION READY'), findsOneWidget);
    expect(repositories.single.isAdminAuthorized, isTrue);
    expect(source.reads, 0);
    source.revoke();
    await tester.pumpAndSettle();
    expect(find.text('Session ended. Protected data cleared.'), findsOneWidget);
    expect(find.text('Scope: ADMIN'), findsNothing);
    await cleanup(tester);
  });

  testWidgets('E1-05 inactive admin never reaches ready state', (tester) async {
    source.active = false;
    await tester.pumpWidget(page(admin: true));
    await tester.pumpAndSettle();
    expect(find.text('E1 SESSION READY'), findsNothing);
    expect(repositories.single.isAdminAuthorized, isFalse);
    await cleanup(tester);
  });

  testWidgets('E1-06 wrong UID cannot display a profile', (tester) async {
    await tester.pumpWidget(page(uid: 'bob'));
    await tester.pumpAndSettle();
    expect(find.text('E1 SESSION READY'), findsNothing);
    expect(find.text('Profile: alice'), findsNothing);
    await cleanup(tester);
  });

  testWidgets('E1-07 explicit sign out releases repository before callback', (tester) async {
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pump();
    expect(logouts, 1);
    expect(repositories.single.sessionActive, isFalse);
    expect(find.text('Available points: 70'), findsNothing);
    await cleanup(tester);
  });

  testWidgets('E1-08 changing session key disposes old repository', (tester) async {
    await tester.pumpWidget(page(key: const ValueKey('user')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(page(admin: true, key: const ValueKey('admin')));
    await tester.pumpAndSettle();
    expect(repositories, hasLength(2));
    expect(repositories.first.sessionActive, isFalse);
    expect(find.text('Scope: ADMIN'), findsOneWidget);
    expect(find.text('Available points: 70'), findsNothing);
    await cleanup(tester);
  });
}
