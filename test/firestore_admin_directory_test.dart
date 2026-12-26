import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cyclo_recycle_tracker/services/firestore_admin_directory_mapper.dart';
import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'firestore_admin_scope_test.dart' show FakeRoleSource;
import 'firestore_recycling_history_test.dart' show recordData;
import 'firestore_user_profile_test.dart' show profileData;

AdminDirectoryDocuments directoryFixture() => AdminDirectoryDocuments(
  users: [
    CatalogueDocument('alice', profileData()),
    CatalogueDocument('bob', {
      ...profileData(), 'username': 'bob', 'username_normalized': 'bob',
      'full_name': 'Bob Example', 'email': 'bob@example.com',
    }),
  ],
  admins: [
    const CatalogueDocument('admin-uid', {
      'username': 'admin', 'display_name': 'Test Admin', 'is_active': true,
    }),
    const CatalogueDocument('inactive-uid', {
      'username': 'inactive', 'display_name': 'Inactive Admin', 'is_active': false,
    }),
  ],
  records: [
    CatalogueDocument('REC-A', recordData()),
    CatalogueDocument('REC-B', {...recordData(status: 'APPROVED'),
      'user_id': 'bob', 'user_name_snapshot': 'Bob',
      'created_at': Timestamp.fromDate(DateTime.utc(2026, 12, 26)),
    }),
  ],
);

class FakeDirectorySource extends FakeRoleSource
    implements FirestoreAdminDirectorySource {
  AdminDirectoryDocuments docs = directoryFixture();
  int directoryReads = 0;
  Completer<void>? directoryGate;
  Object? directoryFailure;

  @override
  Future<AdminDirectoryDocuments> readAdminDirectory(String uid) async {
    if (uid != currentUid || !active) throw StateError('Admin access denied.');
    directoryReads++;
    if (directoryGate != null) await directoryGate!.future;
    if (directoryFailure != null) throw directoryFailure!;
    return docs;
  }
}

void main() {
  test('D6.2-01 maps cross-user records and password-free identities', () {
    final d = FirestoreAdminDirectoryMapper.map(directoryFixture(), adminUid: 'admin-uid');
    expect(d.users.map((u) => u.uid), ['alice', 'bob']);
    expect(d.users.every((u) => u.legacyUser.password.isEmpty), true);
    expect(d.admins.map((a) => a.isActive), [true, false]);
    expect(d.admins.every((a) => a.legacyAdmin.password.isEmpty), true);
    expect(d.records.map((r) => r.id), ['REC-B', 'REC-A']);
  });

  test('D6.2-02 malformed admin identity rejected', () {
    expect(() => FirestoreAdminDirectoryMapper.admin('bad', {
      'username': 'bad', 'display_name': 'Bad', 'is_active': 'true',
    }), throwsFormatException);
  });

  test('D6.2-03 deleted and malformed owner records rejected', () {
    final d = directoryFixture();
    for (final patch in [{'is_deleted': true}, {'user_id': null}]) {
      expect(() => FirestoreAdminDirectoryMapper.map(AdminDirectoryDocuments(
        users: d.users, admins: d.admins, records: [
          CatalogueDocument('BAD', {...recordData(), ...patch}),
        ],
      ), adminUid: 'admin-uid'), throwsFormatException);
    }
  });

  test('D6.2-04 duplicate IDs and missing active admin rejected', () {
    final d = directoryFixture();
    expect(() => FirestoreAdminDirectoryMapper.map(AdminDirectoryDocuments(
      users: [...d.users, d.users.first], admins: d.admins, records: d.records,
    ), adminUid: 'admin-uid'), throwsFormatException);
    expect(() => FirestoreAdminDirectoryMapper.map(d, adminUid: 'inactive-uid'),
        throwsStateError);
  });

  group('Admin directory repository', () {
    late FakeDirectorySource source;
    late FirestoreCycloRepository repo;
    setUp(() {
      source = FakeDirectorySource();
      repo = FirestoreCycloRepository.withSource(source, adminScope: true);
    });
    tearDown(() async {
      repo.dispose();
      await source.roles.close();
      await source.uids.close();
    });

    test('D6.2-05 no privileged data until verified load', () async {
      expect(repo.users, isEmpty);
      expect(repo.admins, isEmpty);
      expect(repo.records, isEmpty);
      await repo.refreshAdminDirectory();
      expect(repo.isAdminDirectoryLoaded, true);
      expect(repo.users.length, 2);
      expect(repo.admins.length, 2);
      expect(repo.records.length, 2);
      expect(source.checks, 2);
      expect(source.directoryReads, 1);
      expect(repo.adminDirectoryError, isNull);
    });

    test('D6.2-06 normal scope cannot request admin directory', () async {
      final normal = FirestoreCycloRepository.withSource(source);
      try {
        expect(() => normal.refreshAdminDirectory(), throwsStateError);
        await expectLater(normal.fetchUsers(), throwsUnsupportedError);
        await expectLater(normal.fetchAdmins(), throwsUnsupportedError);
        expect(source.directoryReads, 0);
      } finally {
        normal.dispose();
      }
    });

    test('D6.2-07 inactive role blocked before privileged query', () async {
      source.active = false;
      await expectLater(repo.refreshAdminDirectory(), throwsStateError);
      expect(source.directoryReads, 0);
      expect(repo.adminDirectory, isNull);
    });

    test('D6.2-08 contract methods return correct admin-visible data', () async {
      final results = await Future.wait([
        repo.fetchUsers(), repo.fetchAdmins(), repo.fetchRecords(),
      ]);
      expect(results.map((items) => items.length), [2, 2, 2]);
      expect(source.directoryReads, 1);
      expect(repo.recordsForUser('bob').single.id, 'REC-B');
      expect(repo.recordById('REC-A')!.userId, 'alice');
      repo.records.first.status = 'Rejected';
      expect(repo.recordById('REC-B')!.isApproved, true);
      expect(() => repo.adminDirectory!.records.clear(), throwsUnsupportedError);
    });

    test('D6.2-09 role revocation clears privileged caches', () async {
      await repo.refreshAdminDirectory();
      source.revoke();
      expect(repo.adminDirectory, isNull);
      expect(repo.records, isEmpty);
      expect(repo.users, isEmpty);
      expect(repo.admins, isEmpty);
      expect(repo.recordById('REC-A'), isNull);
    });

    test('D6.2-10 late result cannot publish after logout', () async {
      source.directoryGate = Completer<void>();
      final pending = repo.refreshAdminDirectory();
      final rejected = expectLater(pending, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      expect(source.directoryReads, 1);
      source.logout();
      source.directoryGate!.complete();
      await rejected;
      expect(repo.adminDirectory, isNull);
    });

    test('D6.2-11 post-query role check blocks silent revocation', () async {
      source.directoryGate = Completer<void>();
      final pending = repo.refreshAdminDirectory();
      final rejected = expectLater(pending, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      expect(source.directoryReads, 1);
      source.active = false; // no stream event; final server role lookup must deny
      source.directoryGate!.complete();
      await rejected;
      expect(repo.sessionActive, false);
      expect(repo.adminDirectory, isNull);
    });

    test('D6.2-12 failed refresh clears prior directory and permits retry', () async {
      await repo.refreshAdminDirectory();
      source.directoryFailure = StateError('Network error');
      await expectLater(repo.refreshAdminDirectory(), throwsStateError);
      expect(repo.adminDirectory, isNull);
      expect(repo.adminDirectoryError, same(source.directoryFailure));
      expect(repo.isAdminDirectoryLoading, false);
      source.directoryFailure = null;
      await repo.refreshAdminDirectory();
      expect(repo.isAdminDirectoryLoaded, true);
      expect(repo.adminDirectoryError, isNull);
    });

    test('D6.2-13 permission denied invalidates admin session', () async {
      await repo.refreshAdminDirectory();
      source.directoryFailure = FirebaseException(
        plugin: 'cloud_firestore', code: 'permission-denied',
      );
      await expectLater(repo.refreshAdminDirectory(), throwsA(isA<FirebaseException>()));
      expect(repo.sessionActive, false);
      expect(repo.adminDirectory, isNull);
    });
  });
}
