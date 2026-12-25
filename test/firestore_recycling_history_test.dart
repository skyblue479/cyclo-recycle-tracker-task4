import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:cyclo_recycle_tracker/services/firestore_record_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> recordData({String status = 'PENDING'}) {
  final approved = status == 'APPROVED';
  final rejected = status == 'REJECTED';
  final time = Timestamp.fromDate(DateTime.utc(2026, 12, 25));
  return {
    'user_id': 'alice', 'user_name_snapshot': 'Alice',
    'submitted_material_id': 'MAT-001', 'submitted_material_name': 'Plastic',
    'submitted_centre_id': 'CTR-001', 'submitted_centre_name': 'Centre',
    'submitted_weight_kg': 2.5, 'estimated_points': 25,
    'created_at': time, 'evidence_path': 'evidence/alice/record.jpg',
    'evidence_name': 'record.jpg', 'status': status,
    'verified_material_id': approved ? 'MAT-001' : null,
    'verified_material_name': approved ? 'Plastic' : null,
    'verified_weight_kg': approved ? 2.0 : null,
    'awarded_points': approved ? 20 : 0, 'points_credited': approved,
    'verified_by': approved || rejected ? 'admin-uid' : null,
    'verified_at': approved || rejected ? time : null,
    'rejection_reason': rejected ? 'Unreadable weight' : null,
    'admin_notes': '', 'is_deleted': false,
  };
}

class FakeRecordSource implements FirestoreCatalogueSource, FirestoreRecordSource {
  @override
  String? currentUid = 'alice';
  final changes = StreamController<String?>.broadcast(sync: true);
  List<CatalogueDocument> docs = [CatalogueDocument('REC-1', recordData())];
  Completer<void>? gate;
  Object? failure;
  int reads = 0;

  @override
  Stream<String?> get uidChanges => changes.stream;

  @override
  Future<List<CatalogueDocument>> readCollection(String collection) async => [];

  @override
  Future<List<CatalogueDocument>> readOwnRecords(String uid) async {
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
  test('D5.2-01 pending preserves estimate without awarding points', () {
    final item = FirestoreRecordMapper.record('REC-1', recordData(), ownerUid: 'alice');
    expect(item.userId, 'alice');
    expect(item.materialId, 'MAT-001');
    expect(item.estimatedPoints, 25);
    expect(item.awardedPoints, 0);
    expect(item.pointsCredited, false);
    expect(item.evidencePath, 'evidence/alice/record.jpg');
    final legacy = item.toLegacyRecord();
    expect(legacy.status, 'Pending');
    expect(legacy.awardedPoints, isNull);
    expect(legacy.effectivePoints, 25);
    expect(legacy.hasEvidence, false);
  });

  test('D5.2-02 approved uses verified weight and award', () {
    final item = FirestoreRecordMapper.record('REC-2',
        recordData(status: 'APPROVED'), ownerUid: 'alice');
    expect(item.toLegacyRecord().effectiveWeight, 2.0);
    expect(item.toLegacyRecord().effectivePoints, 20);
    expect(item.pointsCredited, true);
    expect(item.verifiedBy, 'admin-uid');
  });

  test('D5.2-03 rejected has zero award and reason', () {
    final item = FirestoreRecordMapper.record('REC-3',
        recordData(status: 'REJECTED'), ownerUid: 'alice');
    expect(item.toLegacyRecord().isRejected, true);
    expect(item.toLegacyRecord().effectivePoints, 0);
    expect(item.rejectionReason, 'Unreadable weight');
  });

  test('D5.2-04 rejects cross-user and soft-deleted documents', () {
    for (final patch in [
      {'user_id': 'bob'}, {'is_deleted': true}, {'is_deleted': null},
    ]) {
      expect(() => FirestoreRecordMapper.record('REC-X',
          {...recordData(), ...patch}, ownerUid: 'alice'), throwsFormatException);
    }
  });

  test('D5.2-05 rejects malformed status weight or timestamp', () {
    for (final patch in [
      {'status': 'UNKNOWN'}, {'submitted_weight_kg': 0},
      {'submitted_weight_kg': 1001}, {'created_at': 'today'},
    ]) {
      expect(() => FirestoreRecordMapper.record('REC-X',
          {...recordData(), ...patch}, ownerUid: 'alice'), throwsFormatException);
    }
  });

  test('D5.2-06 rejects invalid credit and verification metadata', () {
    expect(() => FirestoreRecordMapper.record('REC-X',
        {...recordData(), 'awarded_points': 25}, ownerUid: 'alice'),
        throwsFormatException);
    expect(() => FirestoreRecordMapper.record('REC-X',
        {...recordData(status: 'APPROVED'), 'verified_by': null},
        ownerUid: 'alice'), throwsFormatException);
  });

  group('Owner history repository', () {
    late FakeRecordSource source;
    late FirestoreCycloRepository repo;
    setUp(() {
      source = FakeRecordSource();
      repo = FirestoreCycloRepository.withSource(source);
    });
    tearDown(() async {
      repo.dispose();
      await source.changes.close();
    });

    test('D5.2-07 own history only; other UID denied before source read', () async {
      await expectLater(repo.fetchRecordsForUser('bob'), throwsStateError);
      expect(source.reads, 0);
      final records = await repo.fetchRecordsForUser('alice');
      expect(records.single.id, 'REC-1');
      expect(repo.recordsForUser('bob'), isEmpty);
      expect(repo.isHistoryLoaded, true);
    });

    test('D5.2-08 distinguishes empty history from unloaded history', () async {
      expect(repo.isHistoryLoaded, false);
      source.docs = [];
      await repo.refreshOwnHistory();
      expect(repo.isHistoryLoaded, true);
      expect(repo.history, isEmpty);
      expect(repo.historyError, isNull);
    });

    test('D5.2-09 legacy record mutations do not affect immutable cache', () async {
      await repo.refreshOwnHistory();
      repo.records.single.status = 'Approved';
      expect(repo.recordById('REC-1')!.status, 'Pending');
      expect(repo.history.single.status, 'PENDING');
      expect(() => repo.history.clear(), throwsUnsupportedError);
    });

    test('D5.2-10 malformed response fails closed and clears old records', () async {
      await repo.refreshOwnHistory();
      source.docs = [CatalogueDocument('REC-X', {...recordData(), 'user_id': 'bob'})];
      await expectLater(repo.refreshOwnHistory(), throwsFormatException);
      expect(repo.history, isEmpty);
      expect(repo.isHistoryLoaded, false);
      expect(repo.historyError, isA<FormatException>());
    });

    test('D5.2-11 logout prevents pending history response publication', () async {
      source.gate = Completer<void>();
      final pending = repo.refreshOwnHistory();
      final rejected = expectLater(pending, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      source.logout();
      source.gate!.complete();
      await rejected;
      expect(repo.records, isEmpty);
      expect(repo.isHistoryLoaded, false);
    });

    test('D5.2-12 concurrent refresh and newest first order', () async {
      source.docs = [
        CatalogueDocument('OLD', {...recordData(),
          'created_at': Timestamp.fromDate(DateTime.utc(2026, 12, 24))}),
        CatalogueDocument('NEW', recordData()),
      ];
      final a = repo.refreshOwnHistory();
      final b = repo.refreshOwnHistory();
      expect(identical(a, b), true);
      await Future.wait([a, b]);
      expect(source.reads, 1);
      expect(repo.history.map((item) => item.id), ['NEW', 'OLD']);
    });
  });
}
