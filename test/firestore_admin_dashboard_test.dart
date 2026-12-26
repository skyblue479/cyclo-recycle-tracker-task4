import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:cyclo_recycle_tracker/services/firestore_notification_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

import 'firestore_admin_directory_test.dart' show FakeDirectorySource, directoryFixture;
import 'firestore_notifications_test.dart' show notice;
import 'firestore_recycling_history_test.dart' show recordData;

class FakeSystemSource extends FakeDirectorySource
    implements FirestoreAdminNotificationSource {
  List<CatalogueDocument> notices = [
    notice('P1', 'alice', 24),
    notice('P2', 'bob', 23),
    notice('B1', null, 25),
  ];
  int notificationReads = 0;
  Completer<void>? notificationGate;
  Object? notificationFailure;

  @override
  Future<List<CatalogueDocument>> readSystemNotifications(String uid) async {
    if (uid != currentUid || !active) throw StateError('Admin access denied.');
    notificationReads++;
    if (notificationGate != null) await notificationGate!.future;
    if (notificationFailure != null) throw notificationFailure!;
    return notices;
  }
}

void main() {
  test('D6.3-01 maps personal and broadcast system notices newest first', () {
    final items = FirestoreNotificationMapper.system([
      notice('P1', 'alice', 24), notice('P2', 'bob', 23), notice('B1', null, 25),
    ]);
    expect(items.map((n) => n.id), ['B1', 'P1', 'P2']);
    expect(items.first.toLegacy().userId, '*');
    expect(items.every((n) => !n.isRead), true);
  });

  test('D6.3-02 rejects malformed recipient and duplicate IDs', () {
    final original = notice('X', null, 25);
    for (final data in [
      {...original.data, 'recipient_uid': 42},
      {...original.data, 'recipient_uid': ''},
      Map<String, dynamic>.of(original.data)..remove('recipient_uid'),
    ]) {
      expect(() => FirestoreNotificationMapper.system([
        CatalogueDocument('X', data),
      ]), throwsFormatException);
    }
    expect(() => FirestoreNotificationMapper.system([original, original]),
        throwsFormatException);
  });

  group('Admin dashboard and system inbox', () {
    late FakeSystemSource source;
    late FirestoreCycloRepository repo;

    setUp(() {
      source = FakeSystemSource();
      repo = FirestoreCycloRepository.withSource(source, adminScope: true);
    });
    tearDown(() async {
      repo.dispose();
      await source.roles.close();
      await source.uids.close();
    });

    test('D6.3-03 metrics unavailable before successful directory load', () {
      expect(repo.dashboardMetrics, isNull);
      expect(repo.isSystemNotificationsLoaded, false);
      expect(repo.notifications, isEmpty);
    });

    test('D6.3-04 metrics exclude pending and rejected estimates', () async {
      final d = directoryFixture();
      source.docs = AdminDirectoryDocuments(
        users: d.users, admins: d.admins, records: [
          ...d.records, CatalogueDocument('REC-R', recordData(status: 'REJECTED')),
        ],
      );
      await repo.refreshAdminDirectory();
      final metrics = repo.dashboardMetrics!;
      expect(metrics.pending, 1);
      expect(metrics.approved, 1);
      expect(metrics.rejected, 1);
      expect(metrics.totalSubmissions, 3);
      expect(metrics.verifiedWeight, 2.0);
      expect(metrics.pointsCredited, 20);
    });

    test('D6.3-05 loaded empty directory yields real zero metrics', () async {
      final d = directoryFixture();
      source.docs = AdminDirectoryDocuments(users: d.users, admins: d.admins, records: []);
      await repo.refreshAdminDirectory();
      expect(repo.dashboardMetrics!.totalSubmissions, 0);
      expect(repo.dashboardMetrics!.verifiedWeight, 0);
      expect(repo.dashboardMetrics!.pointsCredited, 0);
    });

    test('D6.3-06 admin system notifications require role before and after query', () async {
      final items = await repo.fetchNotifications();
      expect(items.length, 3);
      expect(source.checks, 2);
      expect(source.notificationReads, 1);
      expect(repo.isSystemNotificationsLoaded, true);
      expect(repo.notificationsForUser('alice').map((n) => n.id), ['B1', 'P1']);
      expect(repo.notificationsForUser('bob').map((n) => n.id), ['B1', 'P2']);
      expect(repo.inbox, isEmpty);
    });

    test('D6.3-07 user scope cannot read system notifications', () {
      final normal = FirestoreCycloRepository.withSource(source);
      try {
        expect(() => normal.refreshSystemNotifications(), throwsStateError);
        expect(source.notificationReads, 0);
      } finally {
        normal.dispose();
      }
    });

    test('D6.3-08 unauthorized admin cannot query system notices', () async {
      source.active = false;
      await expectLater(repo.refreshSystemNotifications(), throwsStateError);
      expect(source.notificationReads, 0);
      expect(repo.systemNotifications, isEmpty);
    });

    test('D6.3-09 notification cache is immutable and writes blocked', () async {
      await repo.refreshSystemNotifications();
      repo.notifications.first.isRead = true;
      expect(repo.systemNotifications.first.isRead, false);
      expect(() => repo.systemNotifications.clear(), throwsUnsupportedError);
      await expectLater(repo.markNotificationRead('P1'), throwsUnsupportedError);
      await expectLater(repo.sendAnnouncement(title: 'Test', message: 'Test'),
          throwsUnsupportedError);
    });

    test('D6.3-10 role revocation clears directory metrics and notifications', () async {
      await repo.refreshAdminDirectory();
      await repo.refreshSystemNotifications();
      source.revoke();
      expect(repo.dashboardMetrics, isNull);
      expect(repo.systemNotifications, isEmpty);
      expect(repo.isSystemNotificationsLoaded, false);
    });

    test('D6.3-11 silent role revocation blocks in-flight notice response', () async {
      source.notificationGate = Completer<void>();
      final pending = repo.refreshSystemNotifications();
      final rejected = expectLater(pending, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      expect(source.notificationReads, 1);
      source.active = false;
      source.notificationGate!.complete();
      await rejected;
      expect(repo.sessionActive, false);
      expect(repo.systemNotifications, isEmpty);
    });

    test('D6.3-12 failed notification refresh clears cache and retry succeeds', () async {
      await repo.refreshSystemNotifications();
      source.notificationFailure = StateError('Offline');
      await expectLater(repo.refreshSystemNotifications(), throwsStateError);
      expect(repo.systemNotifications, isEmpty);
      expect(repo.systemNotificationsError, same(source.notificationFailure));
      expect(repo.isSystemNotificationsLoaded, false);
      source.notificationFailure = null;
      await repo.refreshSystemNotifications();
      expect(repo.isSystemNotificationsLoaded, true);
      expect(repo.systemNotificationsError, isNull);
    });

    test('D6.3-13 server permission denial invalidates privileged session', () async {
      await repo.refreshAdminDirectory();
      source.notificationFailure = FirebaseException(
        plugin: 'cloud_firestore', code: 'permission-denied',
      );
      await expectLater(repo.refreshSystemNotifications(), throwsA(isA<FirebaseException>()));
      expect(repo.sessionActive, false);
      expect(repo.dashboardMetrics, isNull);
      expect(repo.systemNotifications, isEmpty);
    });
  });
}
