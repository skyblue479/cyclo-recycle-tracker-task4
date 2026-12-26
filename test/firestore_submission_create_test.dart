import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:cyclo_recycle_tracker/services/firestore_record_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

import 'firestore_recycling_history_test.dart' show FakeRecordSource, recordData;

class FakeSubmissionWriter extends FakeRecordSource
    implements FirestoreSubmissionWriter {
  final seed = (jsonDecode(File('scripts/catalogue.json').readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  int writes = 0;
  Object? writeFailure;
  bool failReadback = false;

  @override
  Future<void> writePendingSubmission(String uid, String recordId, {
    required String materialId, required String centreId, required double weight,
  }) async {
    if (uid != currentUid) throw StateError('Owner mismatch.');
    if (writeFailure != null) throw writeFailure!;
    final material = seed.singleWhere((row) => row['collection']=='materials' &&
        row['id']==materialId)['data'] as Map;
    final centre = seed.singleWhere((row) => row['collection']=='recycling_centres' &&
        row['id']==centreId)['data'] as Map;
    if (material['is_active'] != true || centre['is_active'] != true ||
        !(centre['accepted_material_ids'] as List).contains(materialId)) {
      throw StateError('Invalid catalogue selection.');
    }
    final rate = material['points_per_kg'] as int;
    final time = Timestamp.fromDate(DateTime.utc(2026,12,26));
    docs = [...docs, CatalogueDocument(recordId, {
      ...recordData(),
      'user_id': uid, 'user_name_snapshot':'Alice Example',
      'submitted_material_id':materialId, 'submitted_material_name':material['name'],
      'submitted_centre_id':centreId, 'submitted_centre_name':centre['name'],
      'submitted_weight_kg':weight, 'points_per_kg_at_submission':rate,
      'estimated_points':(weight*rate).round(),
      'created_at':time, 'updated_at':time,
      'evidence_path':null, 'evidence_name':null,
      'verified_centre_id':null, 'verified_centre_name':null,
      'points_per_kg_at_verification':null, 'deleted_by':null,
      'deleted_at':null, 'last_operation_id':null,
    })];
    writes++;
    if (failReadback) failure = StateError('Readback unavailable.');
  }
}

void main() {
  late FakeSubmissionWriter source;
  late FirestoreCycloRepository repo;
  Future<String> submit({double weight=2.55, String materialId='MAT-001',
      String centreId='CTR-001'}) => repo.createStagedSubmission(
      materialId:materialId,centreId:centreId,weight:weight);
  setUp(() {
    source=FakeSubmissionWriter();
    source.docs=[];
    repo=FirestoreCycloRepository.withSource(source);
  });
  tearDown(() async {
    repo.dispose();
    await source.changes.close();
  });

  test('D7.4-01 stages owner metadata and derives rounded estimate', () async {
    final id=await submit();
    expect(id,matches(r'^REC-[a-f0-9]{32}$'));
    final saved=repo.history.single;
    expect(saved.id,id);
    expect(saved.userId,'alice');
    expect(saved.userName,'Alice Example');
    expect(saved.estimatedPoints,26);
    expect(saved.status,'PENDING');
    expect(saved.awardedPoints,0);
    expect(saved.pointsCredited,false);
    expect(saved.hasEvidenceReference,false);
    expect(source.writes,1);
  });

  test('D7.4-02 invalid weights rejected before writer', () async {
    for(final weight in [0.0,-1.0,1001.0,double.nan,double.infinity]) {
      await expectLater(submit(weight:weight),throwsArgumentError);
    }
    expect(source.writes,0);
  });

  test('D7.4-03 invalid document IDs rejected', () async {
    await expectLater(submit(materialId:'a/b'),throwsArgumentError);
    await expectLater(submit(centreId:''),throwsArgumentError);
    expect(source.writes,0);
  });

  test('D7.4-04 distinct staged submissions receive distinct IDs', () async {
    final first=await submit();
    final second=await submit();
    expect(first,isNot(second));
    expect(repo.history.length,2);
  });

  test('D7.4-05 pending stage survives new repository', () async {
    final id=await submit();
    final fresh=FirestoreCycloRepository.withSource(source);
    try {
      await fresh.refreshOwnHistory();
      expect(fresh.history.single.id,id);
      expect(fresh.history.single.evidencePath,isNull);
    } finally { fresh.dispose(); }
  });

  test('D7.4-06 failed writer does not fabricate cached record', () async {
    source.writeFailure=StateError('Write denied.');
    await expectLater(submit(),throwsStateError);
    expect(source.writes,0);
    expect(repo.history,isEmpty);
  });

  test('D7.4-07 committed stage survives failed readback', () async {
    source.failReadback=true;
    final id=await submit();
    expect(source.writes,1);
    expect(repo.historyError,isA<StateError>());
    source.failure=null;
    await repo.refreshOwnHistory();
    expect(repo.history.single.id,id);
  });

  test('D7.4-08 invalidated session cannot stage', () async {
    source.logout();
    await expectLater(submit(),throwsStateError);
    expect(source.writes,0);
  });

  test('D7.4-09 approved record without evidence reference is rejected', () {
    expect(()=>FirestoreRecordMapper.record('REC-X',{
      ...recordData(status:'APPROVED'),'evidence_path':null,
    },ownerUid:'alice'),throwsFormatException);
  });

  test('D7.4-10 legacy photo submission remains disabled', () async {
    await expectLater(repo.createSubmission(
      userId:'alice',userName:'Alice',material:'Plastic',weight:2.5,
      estimatedPoints:25,collectionPoint:'Centre',evidence:[1,2,3],
      evidenceName:'photo.jpg',
    ),throwsUnsupportedError);
    expect(source.writes,0);
  });
}
