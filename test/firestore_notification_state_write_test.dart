import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'firestore_notifications_test.dart' show FakeNotificationSource, fixture, state;

class FakeStateWriter extends FakeNotificationSource
    implements FirestoreNotificationStateWriter {
  int writes = 0;
  Object? writeFailure;

  @override
  Future<void> writeOwnNotificationState(
    String uid, String notificationId, {required bool hide}
  ) async {
    if (uid != currentUid) throw StateError('Wrong owner.');
    if (writeFailure != null) throw writeFailure!;
    if (![...docs.personal, ...docs.broadcasts].any((d) => d.id == notificationId)) {
      throw StateError('Unknown notification.');
    }
    writes++;
    final states = {for (final d in docs.states) d.id: d};
    final previous = states[notificationId]?.data;
    states[notificationId] = state(notificationId,
      read: previous?['is_read'] == true || !hide,
      hidden: previous?['is_hidden'] == true || hide,
    );
    docs = NotificationDocuments(
      personal: docs.personal, broadcasts: docs.broadcasts,
      states: states.values.toList(),
    );
  }
}

void main() {
  late FakeStateWriter source;
  late FirestoreCycloRepository repo;
  setUp(() {
    source = FakeStateWriter();
    source.docs = fixture(states: []);
    repo = FirestoreCycloRepository.withSource(source);
  });
  tearDown(() async {
    repo.dispose();
    await source.changes.close();
  });

  test('D7.1-01 mark read writes then refreshes confirmed inbox', () async {
    await repo.refreshOwnNotifications();
    expect(repo.unreadNotificationCount, 3);
    await repo.markNotificationRead('P1');
    expect(source.writes, 1);
    expect(repo.inbox.singleWhere((n) => n.id == 'P1').isRead, true);
    expect(repo.unreadNotificationCount, 2);
  });

  test('D7.1-02 hide removes only personal inbox item', () async {
    await repo.deleteNotification('B1');
    expect(repo.inbox.map((n) => n.id), ['P1','B2']);
    expect(source.docs.broadcasts.length, 2);
  });

  test('D7.1-03 repeated actions preserve both monotonic flags', () async {
    await repo.markNotificationRead('B1');
    await repo.deleteNotification('B1');
    await repo.markNotificationRead('B1');
    final saved = source.docs.states.singleWhere((d) => d.id == 'B1');
    expect(saved.data['is_read'], true);
    expect(saved.data['is_hidden'], true);
    expect(repo.inbox.any((n) => n.id == 'B1'), false);
  });

  test('D7.1-04 invalid ID rejected before write', () async {
    await expectLater(repo.markNotificationRead('a/b'), throwsArgumentError);
    expect(source.writes, 0);
  });

  test('D7.1-05 failed write does not optimistically change inbox', () async {
    await repo.refreshOwnNotifications();
    source.writeFailure = StateError('Denied');
    await expectLater(repo.markNotificationRead('P1'), throwsStateError);
    expect(repo.unreadNotificationCount, 3);
    expect(source.writes, 0);
  });

  test('D7.1-06 committed write remains successful if refresh fails', () async {
    source.failure = StateError('Read failed');
    await repo.markNotificationRead('P1');
    expect(source.writes, 1);
    expect(repo.inboxError, same(source.failure));
    expect(repo.isInboxLoaded, false);
    source.failure = null;
    await repo.refreshOwnNotifications();
    expect(repo.inbox.singleWhere((n) => n.id == 'P1').isRead, true);
  });

  test('D7.1-07 new repository reads persistent fake state', () async {
    await repo.deleteNotification('B1');
    final fresh = FirestoreCycloRepository.withSource(source);
    try {
      await fresh.refreshOwnNotifications();
      expect(fresh.inbox.any((n) => n.id == 'B1'), false);
    } finally {
      fresh.dispose();
    }
  });

  test('D7.1-08 logged out session cannot write', () async {
    source.logout();
    await expectLater(repo.deleteNotification('P1'), throwsStateError);
    expect(source.writes, 0);
  });
}
