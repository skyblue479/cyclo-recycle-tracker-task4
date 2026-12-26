import 'dart:async';

import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeRoleSource implements FirestoreCatalogueSource, FirestoreAdminRoleSource {
  @override
  String? currentUid = 'admin-uid';
  final uids = StreamController<String?>.broadcast(sync: true);
  final roles = StreamController<bool>.broadcast(sync: true);
  bool active = true;
  int checks = 0;
  Object? failure;
  Completer<void>? gate;

  @override
  Stream<String?> get uidChanges => uids.stream;

  @override
  Future<List<CatalogueDocument>> readCollection(String collection) async => [];

  @override
  Future<bool> readActiveAdminRole(String uid) async {
    if (uid != currentUid) throw StateError('Wrong role owner.');
    checks++;
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
    return active;
  }

  @override
  Stream<bool> watchActiveAdminRole(String uid) => roles.stream;

  void revoke() {
    active = false;
    roles.add(false);
  }

  void logout() {
    currentUid = null;
    uids.add(null);
  }
}

void main() {
  late FakeRoleSource source;
  late FirestoreCycloRepository repo;

  setUp(() {
    source = FakeRoleSource();
    repo = FirestoreCycloRepository.withSource(source, adminScope: true);
  });
  tearDown(() async {
    repo.dispose();
    await source.roles.close();
    await source.uids.close();
  });

  test('D6.1-01 requested scope does not itself grant admin privileges', () {
    expect(repo.adminScope, true);
    expect(repo.isAdminAuthorized, false);
    source.roles.add(true);
    expect(repo.isAdminAuthorized, false);
    expect(source.checks, 0);
  });

  test('D6.1-02 active server role authorizes admin scope', () async {
    await repo.verifyAdminSession();
    expect(repo.isAdminAuthorized, true);
    expect(source.checks, 1);
    await repo.verifyAdminSession();
    expect(source.checks, 2);
  });

  test('D6.1-03 user scope cannot request privileged authorization', () {
    final userRepo = FirestoreCycloRepository.withSource(source);
    try {
      expect(userRepo.isAdminAuthorized, false);
      expect(() => userRepo.verifyAdminSession(), throwsStateError);
      expect(source.checks, 0);
    } finally {
      userRepo.dispose();
    }
  });

  test('D6.1-04 inactive role denies and invalidates requested admin scope', () async {
    source.active = false;
    await expectLater(repo.verifyAdminSession(), throwsStateError);
    expect(repo.isAdminAuthorized, false);
    expect(repo.sessionActive, false);
  });

  test('D6.1-05 server role revocation permanently invalidates scope', () async {
    await repo.verifyAdminSession();
    source.revoke();
    expect(repo.isAdminAuthorized, false);
    expect(repo.sessionActive, false);
    source.active = true;
    source.roles.add(true);
    expect(repo.isAdminAuthorized, false);
    expect(() => repo.verifyAdminSession(), throwsStateError);
  });

  test('D6.1-06 server lookup failure invalidates existing authorization', () async {
    await repo.verifyAdminSession();
    source.failure = StateError('Offline');
    await expectLater(repo.verifyAdminSession(), throwsStateError);
    expect(repo.isAdminAuthorized, false);
    expect(repo.sessionActive, false);
  });

  test('D6.1-07 late authorization cannot revive revoked session', () async {
    source.gate = Completer<void>();
    final pending = repo.verifyAdminSession();
    final rejected = expectLater(pending, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    source.revoke();
    source.active = true;
    source.gate!.complete();
    await rejected;
    expect(repo.isAdminAuthorized, false);
  });

  test('D6.1-08 concurrent authorization checks coalesce', () async {
    final a = repo.verifyAdminSession();
    final b = repo.verifyAdminSession();
    expect(identical(a, b), true);
    await Future.wait([a, b]);
    expect(source.checks, 1);
  });

  test('D6.1-09 admin scope cannot mix own-user data operations', () async {
    await repo.verifyAdminSession();
    expect(() => repo.refreshOwnProfile(), throwsStateError);
    expect(() => repo.refreshOwnHistory(), throwsStateError);
    expect(() => repo.refreshOwnNotifications(), throwsStateError);
    expect(() => repo.refreshOwnRedemptions(), throwsStateError);
  });

  test('D6.1-10 logout invalidates authorized admin session', () async {
    await repo.verifyAdminSession();
    source.logout();
    expect(repo.isAdminAuthorized, false);
    expect(repo.sessionActive, false);
  });

  test('D6.1-11 role stream error invalidates session', () async {
    await repo.verifyAdminSession();
    source.roles.addError(StateError('Role stream unavailable'));
    expect(repo.isAdminAuthorized, false);
    expect(repo.sessionActive, false);
  });
}
