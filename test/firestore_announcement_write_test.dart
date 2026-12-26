import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'firestore_admin_dashboard_test.dart' show FakeSystemSource;

class FakeAnnouncementWriter extends FakeSystemSource
    implements FirestoreAnnouncementWriter {
  int writes = 0;
  Object? writeFailure;
  bool failReadback = false;
  Completer<void>? writeGate;

  @override
  Future<void> writeAnnouncement(String uid, String operationId,
      {required String title, required String message}) async {
    if (writeGate != null) await writeGate!.future;
    if (uid != currentUid || !active) throw StateError('Admin denied.');
    if (writeFailure != null) throw writeFailure!;
    final existing = notices.where((n) => n.id == operationId);
    if (existing.isNotEmpty) {
      final d = existing.single.data;
      if (d['title'] == title && d['message'] == message &&
          d['created_by'] == uid) {
        return;
      }
      throw StateError('Operation already used.');
    }
    notices = [...notices, CatalogueDocument(operationId, {
      'recipient_uid': null, 'title': title, 'message': message,
      'type': 'announcement', 'record_id': null,
      'operation_id': operationId, 'created_by': uid,
      'created_at': Timestamp.fromDate(DateTime.utc(2026, 12, 26)),
    })];
    writes++;
    if (failReadback) notificationFailure = StateError('Readback failed.');
  }
}

void main() {
  late FakeAnnouncementWriter source;
  late FirestoreCycloRepository repo;

  setUp(() {
    source = FakeAnnouncementWriter();
    repo = FirestoreCycloRepository.withSource(source, adminScope: true);
  });
  tearDown(() async {
    repo.dispose();
    await source.roles.close();
    await source.uids.close();
  });

  test('D7.3-01 publishes one immutable broadcast and refreshes cache', () async {
    await repo.sendAnnouncement(title: ' Campaign ', message: ' First\nSecond ');
    expect(source.writes, 1);
    final notice = source.notices.last;
    expect(notice.id, matches(r'^ANN-[a-f0-9]{32}$'));
    expect(notice.data['recipient_uid'], isNull);
    expect(notice.data['record_id'], isNull);
    expect(notice.data['operation_id'], notice.id);
    expect(notice.data['created_by'], 'admin-uid');
    expect(notice.data['type'], 'announcement');
    expect(notice.data['title'], 'Campaign');
    expect(notice.data['message'], 'First\nSecond');
    expect(repo.isSystemNotificationsLoaded, true);
    expect(repo.systemNotifications.first.id, notice.id);
    expect(repo.notificationsForUser('alice').any((n) => n.id == notice.id), true);
    expect(repo.notificationsForUser('bob').any((n) => n.id == notice.id), true);
  });

  test('D7.3-02 normal scope cannot send announcements', () async {
    final normal = FirestoreCycloRepository.withSource(source);
    try {
      await expectLater(normal.sendAnnouncement(title:'Test',message:'Test'),
          throwsUnsupportedError);
      expect(source.writes,0);
    } finally { normal.dispose(); }
  });

  test('D7.3-03 inactive admin rejected before write', () async {
    source.active=false;
    await expectLater(repo.sendAnnouncement(title:'Test',message:'Test'),
        throwsStateError);
    expect(source.writes,0);
    expect(repo.sessionActive,false);
  });

  test('D7.3-04 blank and oversized text rejected before write', () async {
    for (final pair in [
      [' ', 'Message'], ['Title', '\n\t'],
      [List.filled(121,'x').join(), 'Message'],
      ['Title',List.filled(2001,'x').join()],
    ]) {
      await expectLater(repo.sendAnnouncement(title:pair[0],message:pair[1]),
          throwsArgumentError);
    }
    expect(source.writes,0);
  });

  test('D7.3-05 separate sends have distinct operation IDs', () async {
    await repo.sendAnnouncement(title:'Same',message:'Same');
    await repo.sendAnnouncement(title:'Same',message:'Same');
    expect(source.writes,2);
    final ids=source.notices.where((n)=>n.id.startsWith('ANN-'))
        .map((n)=>n.id).toSet();
    expect(ids.length,2);
  });

  test('D7.3-06 failed write preserves existing cache', () async {
    await repo.refreshSystemNotifications();
    source.writeFailure=StateError('Write failed.');
    await expectLater(repo.sendAnnouncement(title:'Test',message:'Test'),
        throwsStateError);
    expect(source.writes,0);
    expect(repo.systemNotifications.length,3);
  });

  test('D7.3-07 committed write is not reported failed by readback', () async {
    source.failReadback=true;
    await repo.sendAnnouncement(title:'Test',message:'Test');
    expect(source.writes,1);
    expect(repo.isSystemNotificationsLoaded,false);
    expect(repo.systemNotificationsError,isA<StateError>());
    source.notificationFailure=null;
    await repo.refreshSystemNotifications();
    expect(repo.systemNotifications.length,4);
  });

  test('D7.3-08 permission denial invalidates privileged session', () async {
    source.writeFailure=FirebaseException(
        plugin:'cloud_firestore',code:'permission-denied');
    await expectLater(repo.sendAnnouncement(title:'Test',message:'Test'),
        throwsA(isA<FirebaseException>()));
    expect(repo.sessionActive,false);
    expect(repo.systemNotifications,isEmpty);
  });

  test('D7.3-09 role revocation during pending write denies fake transaction', () async {
    source.writeGate=Completer<void>();
    final pending=repo.sendAnnouncement(title:'Test',message:'Test');
    final rejected=expectLater(pending,throwsStateError);
    await Future<void>.delayed(Duration.zero);
    source.revoke();
    source.writeGate!.complete();
    await rejected;
    expect(source.writes,0);
    expect(repo.systemNotifications,isEmpty);
  });

  test('D7.3-10 global notification delete remains unsupported', () async {
    await repo.sendAnnouncement(title:'Test',message:'Test');
    await expectLater(repo.deleteNotification(source.notices.last.id),
        throwsUnsupportedError);
    expect(source.writes,1);
    expect(repo.systemNotifications.length,4);
  });
}
