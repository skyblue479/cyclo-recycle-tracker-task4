import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:cyclo_recycle_tracker/services/firestore_notification_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

CatalogueDocument notice(String id, String? recipient, int day) =>
    CatalogueDocument(id, {
      'recipient_uid': recipient,
      'title': 'Test notice', 'message': 'Test message',
      'type': recipient == null ? 'announcement' : 'approved',
      'created_at': Timestamp.fromDate(DateTime.utc(2026, 12, day)),
    });

CatalogueDocument state(String id, {bool read = false, bool hidden = false}) =>
    CatalogueDocument(id, {'is_read': read, 'is_hidden': hidden});

NotificationDocuments fixture({List<CatalogueDocument>? states}) =>
    NotificationDocuments(
      personal: [notice('P1', 'alice', 24)],
      broadcasts: [notice('B1', null, 25), notice('B2', null, 23)],
      states: states ?? [state('B1', read: true), state('B2', hidden: true)],
    );

class FakeNotificationSource implements FirestoreCatalogueSource, FirestoreNotificationSource {
  @override
  String? currentUid = 'alice';
  final changes = StreamController<String?>.broadcast(sync: true);
  NotificationDocuments docs = fixture();
  Object? failure;
  Completer<void>? gate;
  int reads = 0;

  @override
  Stream<String?> get uidChanges => changes.stream;

  @override
  Future<List<CatalogueDocument>> readCollection(String collection) async => [];

  @override
  Future<NotificationDocuments> readOwnNotifications(String uid) async {
    if (uid != currentUid) throw StateError('Owner mismatch.');
    reads++;
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
    return docs;
  }

  void logout() {
    currentUid = null;
    changes.add(null);
  }
}

void main() {
  test('D5.3-01 merges personal and broadcasts newest first', () {
    final items = FirestoreNotificationMapper.merge(fixture(), ownerUid: 'alice');
    expect(items.map((n) => n.id), ['B1', 'P1']);
    expect(items.first.toLegacy().userId, '*');
    expect(items.last.toLegacy().userId, 'alice');
  });

  test('D5.3-02 missing state defaults unread and visible', () {
    final items = FirestoreNotificationMapper.merge(fixture(states: []), ownerUid: 'alice');
    expect(items.length, 3);
    expect(items.every((n) => !n.isRead), true);
  });

  test('D5.3-03 read and hidden states are user specific', () {
    final alice = FirestoreNotificationMapper.merge(fixture(), ownerUid: 'alice');
    final bob = FirestoreNotificationMapper.merge(NotificationDocuments(
      personal: [], broadcasts: fixture().broadcasts, states: [],
    ), ownerUid: 'bob');
    expect(alice.first.isRead, true);
    expect(bob.first.isRead, false);
    expect(bob.map((n) => n.id), ['B1', 'B2']);
  });

  test('D5.3-04 rejects wrong recipient in either query', () {
    for (final docs in [
      NotificationDocuments(personal: [notice('X', 'bob', 25)], broadcasts: [], states: []),
      NotificationDocuments(personal: [], broadcasts: [notice('X', 'alice', 25)], states: []),
    ]) {
      expect(() => FirestoreNotificationMapper.merge(docs, ownerUid: 'alice'), throwsFormatException);
    }
  });

  test('D5.3-05 rejects malformed state and duplicate documents', () {
    expect(() => FirestoreNotificationMapper.merge(
      fixture(states: [const CatalogueDocument('B1', {'is_read': 'yes', 'is_hidden': false})]),
      ownerUid: 'alice'), throwsFormatException);
    expect(() => FirestoreNotificationMapper.merge(NotificationDocuments(
      personal: [], broadcasts: [notice('B1', null, 25), notice('B1', null, 24)], states: [],
    ), ownerUid: 'alice'), throwsFormatException);
  });

  test('D5.3-06 rejects malformed timestamp or missing recipient field', () {
    final original = notice('X', null, 25);
    for (final data in [
      {...original.data, 'created_at': 'today'},
      Map<String, dynamic>.of(original.data)..remove('recipient_uid'),
    ]) {
      expect(() => FirestoreNotificationMapper.merge(NotificationDocuments(
        personal: [], broadcasts: [CatalogueDocument('X', data)], states: [],
      ), ownerUid: 'alice'), throwsFormatException);
    }
  });

  group('Owner notification repository', () {
    late FakeNotificationSource source;
    late FirestoreCycloRepository repo;

    setUp(() {
      source = FakeNotificationSource();
      repo = FirestoreCycloRepository.withSource(source);
    });

    tearDown(() async {
      repo.dispose();
      await source.changes.close();
    });

    test('D5.3-07 owner inbox and unread count', () async {
      expect(repo.isInboxLoaded, false);
      await repo.refreshOwnNotifications();
      expect(repo.isInboxLoaded, true);
      expect(repo.notifications.length, 2);
      expect(repo.unreadNotificationCount, 1);
      expect(repo.notificationsForUser('bob'), isEmpty);
      expect(repo.notificationsForUser('alice').length, 2);
    });

    test('D5.3-08 legacy object mutation cannot change cached state', () async {
      await repo.refreshOwnNotifications();
      repo.notifications.first.isRead = false;
      expect(repo.inbox.first.isRead, true);
      expect(repo.unreadNotificationCount, 1);
      expect(() => repo.inbox.clear(), throwsUnsupportedError);
    });

    test('D5.3-09 empty successful inbox is distinguishable from failure', () async {
      source.docs = const NotificationDocuments(personal: [], broadcasts: [], states: []);
      await repo.refreshOwnNotifications();
      expect(repo.isInboxLoaded, true);
      expect(repo.inbox, isEmpty);
      expect(repo.inboxError, isNull);
      source.failure = StateError('Offline');
      await expectLater(repo.refreshOwnNotifications(), throwsStateError);
      expect(repo.isInboxLoaded, false);
      expect(repo.inboxError, same(source.failure));
    });

    test('D5.3-10 concurrent requests share one read cycle', () async {
      final a = repo.refreshOwnNotifications();
      final b = repo.refreshOwnNotifications();
      expect(identical(a, b), true);
      await Future.wait([a, b]);
      expect(source.reads, 1);
    });

    test('D5.3-11 logout prevents in-flight notification publication', () async {
      source.gate = Completer<void>();
      final pending = repo.refreshOwnNotifications();
      final rejected = expectLater(pending, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      source.logout();
      source.gate!.complete();
      await rejected;
      expect(repo.inbox, isEmpty);
      expect(repo.isInboxLoaded, false);
    });

    test('D5.3-12 read and hide mutations still blocked', () async {
      await repo.refreshOwnNotifications();
      await expectLater(repo.markNotificationRead('P1'), throwsUnsupportedError);
      await expectLater(repo.deleteNotification('P1'), throwsUnsupportedError);
      expect(repo.unreadNotificationCount, 1);
    });
  });
}
