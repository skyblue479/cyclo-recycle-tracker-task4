import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'firestore_admin_dashboard_test.dart' show FakeSystemSource;
import 'firestore_recycling_history_test.dart' show recordData;

const recordId = 'REC-00000000000000000000000000000001';

class FakeVerificationWriter extends FakeSystemSource
    implements FirestoreVerificationWriter {
  final seed = (jsonDecode(File('scripts/catalogue.json').readAsStringSync()) as List)
      .cast<Map<String,dynamic>>();
  int writes=0;
  Object? writeFailure;
  bool failReadback=false;

  FakeVerificationWriter() {
    docs = AdminDirectoryDocuments(users:docs.users,admins:docs.admins,
      records:[CatalogueDocument(recordId,{...recordData(),'last_operation_id':null})]);
  }

  @override
  Future<List<CatalogueDocument>> readCollection(String collection) async =>
      seed.where((row)=>row['collection']==collection)
          .map((row)=>CatalogueDocument(row['id'] as String,
            row['data'] as Map<String,dynamic>)).toList();

  @override
  Future<void> writeInitialVerification(String uid,String id,{
    String? materialId,double? weight,String? rejectionReason,
  }) async {
    if(uid!=currentUid||!active) throw StateError('Admin denied.');
    if(writeFailure!=null) throw writeFailure!;
    final old=docs.records.singleWhere((d)=>d.id==id).data;
    final approve=rejectionReason==null;
    final status=approve?'APPROVED':'REJECTED';
    if(old['status']==status && old['verified_by']==uid &&
        old['last_operation_id']==id &&
        (approve ? old['verified_material_id']==materialId && old['verified_weight_kg']==weight
            : old['rejection_reason']==rejectionReason)) {
      return;
    }
    if(old['status']!='PENDING') throw StateError('Already verified.');
    if(approve && old['evidence_path']==null) throw StateError('Evidence missing.');
    final time=Timestamp.fromDate(DateTime.utc(2026,12,26));
    final patch=<String,dynamic>{
      'status':status,'verified_by':uid,'verified_at':time,
      'updated_at':time,'last_operation_id':id,
      'rejection_reason':rejectionReason,'points_credited':approve,
      'awarded_points':0,
    };
    var users=docs.users;
    if(approve){
      final material=seed.singleWhere((row)=>row['collection']=='materials' &&
          row['id']==materialId)['data'] as Map;
      final rate=material['points_per_kg'] as int;
      final award=(weight!*rate).round();
      patch.addAll({'verified_material_id':materialId,
        'verified_material_name':material['name'],'verified_weight_kg':weight,
        'points_per_kg_at_verification':rate,'awarded_points':award});
      users=docs.users.map((d)=>d.id==old['user_id']?CatalogueDocument(d.id,{
        ...d.data,
        'available_points':(d.data['available_points'] as int)+award,
        'earned_points':(d.data['earned_points'] as int)+award,
        'last_operation_id':id,
      }):d).toList();
    }
    docs=AdminDirectoryDocuments(users:users,admins:docs.admins,
      records:docs.records.map((d)=>d.id==id?CatalogueDocument(id,{...old,...patch}):d).toList());
    notices=[...notices,CatalogueDocument(id,{
      'recipient_uid':old['user_id'],'title':approve?'Submission approved':'Submission rejected',
      'message':approve?'Your recycling submission has been approved.':rejectionReason,
      'type':approve?'approved':'rejected','record_id':id,'operation_id':id,
      'created_by':uid,'created_at':time,
    })];
    writes++;
    if(failReadback) directoryFailure=StateError('Readback unavailable.');
  }

  void removeEvidence() {
    docs=AdminDirectoryDocuments(users:docs.users,admins:docs.admins,
      records:docs.records.map((d)=>CatalogueDocument(d.id,{
        ...d.data,'evidence_path':null,'evidence_name':null,
      })).toList());
  }
}

void main(){
  late FakeVerificationWriter source;
  late FirestoreCycloRepository repo;
  Future<void> approve({double weight=2,String material='Plastic'}) =>
      repo.approveSubmission(recordId:recordId,verifiedBy:'Untrusted display label',
        verifiedWeight:weight,verifiedMaterial:material);
  Future<void> reject({String reason='Evidence missing'}) =>
      repo.rejectSubmission(recordId:recordId,verifiedBy:'Untrusted display label',reason:reason);
  setUp((){
    source=FakeVerificationWriter();
    repo=FirestoreCycloRepository.withSource(source,adminScope:true);
  });
  tearDown(() async {
    repo.dispose();
    await source.roles.close();
    await source.uids.close();
  });

  test('D7.5-01 approval credits verified award and refreshes both caches',() async {
    await approve();
    final record=repo.adminDirectory!.records.single;
    final wallet=repo.adminDirectory!.users.singleWhere((u)=>u.uid=='alice').wallet;
    expect(record.status,'APPROVED');
    expect(record.estimatedPoints,25);
    expect(record.awardedPoints,20);
    expect(record.verifiedBy,'admin-uid');
    expect(wallet.availablePoints,90);
    expect(wallet.earnedPoints,120);
    expect(wallet.spentPoints,30);
    expect(repo.systemNotifications.any((n)=>n.id==recordId),true);
    expect(repo.dashboardMetrics!.pointsCredited,20);
    expect(source.writes,1);
  });

  test('D7.5-02 same decision retry does not credit twice',() async {
    await approve();
    await approve();
    expect(source.writes,1);
    expect(repo.adminDirectory!.users.singleWhere((u)=>u.uid=='alice').wallet.availablePoints,90);
    await expectLater(approve(weight:3),throwsStateError);
    expect(source.writes,1);
  });

  test('D7.5-03 rejection leaves wallet unchanged and sends reason',() async {
    await reject(reason:'  Evidence missing  ');
    final record=repo.adminDirectory!.records.single;
    expect(record.status,'REJECTED');
    expect(record.awardedPoints,0);
    expect(record.rejectionReason,'Evidence missing');
    expect(repo.adminDirectory!.users.singleWhere((u)=>u.uid=='alice').wallet.availablePoints,70);
    expect(repo.systemNotifications.singleWhere((n)=>n.id==recordId).type,'rejected');
  });

  test('D7.5-04 evidence-less approval denied, rejection still possible',() async {
    source.removeEvidence();
    await expectLater(approve(),throwsStateError);
    expect(source.writes,0);
    await reject();
    expect(source.writes,1);
  });

  test('D7.5-05 invalid weights and unknown material rejected',() async {
    for(final weight in [0.0,-1.0,1001.0,double.nan,double.infinity]){
      await expectLater(approve(weight:weight),throwsArgumentError);
    }
    await expectLater(approve(material:'Missing'),throwsStateError);
    expect(source.writes,0);
  });

  test('D7.5-06 invalid rejection text rejected before writer',() async {
    await expectLater(reject(reason:' '),throwsArgumentError);
    await expectLater(reject(reason:List.filled(501,'x').join()),throwsArgumentError);
    expect(source.writes,0);
  });

  test('D7.5-07 normal scope denied',() async {
    final normal=FirestoreCycloRepository.withSource(source);
    try{
      await expectLater(normal.rejectSubmission(recordId:recordId,verifiedBy:'admin',reason:'Test'),
          throwsUnsupportedError);
      expect(source.writes,0);
    }finally{normal.dispose();}
  });

  test('D7.5-08 inactive admin denied',() async {
    source.active=false;
    await expectLater(reject(),throwsStateError);
    expect(source.writes,0);
    expect(repo.sessionActive,false);
  });

  test('D7.5-09 write failure does not fabricate record or wallet update',() async {
    await repo.refreshAdminDirectory();
    source.writeFailure=StateError('Denied');
    await expectLater(approve(),throwsStateError);
    expect(repo.adminDirectory!.records.single.status,'PENDING');
    expect(source.writes,0);
  });

  test('D7.5-10 committed decision survives failed directory readback',() async {
    source.failReadback=true;
    await approve();
    expect(source.writes,1);
    expect(repo.adminDirectoryError,isA<StateError>());
    source.directoryFailure=null;
    await repo.refreshAdminDirectory();
    expect(repo.adminDirectory!.records.single.status,'APPROVED');
  });

  test('D7.5-11 permission denial invalidates session',() async {
    source.writeFailure=FirebaseException(plugin:'cloud_firestore',code:'permission-denied');
    await expectLater(reject(),throwsA(isA<FirebaseException>()));
    expect(repo.sessionActive,false);
    expect(repo.adminDirectory,isNull);
  });

  test('D7.5-12 initial verification cannot reverse rejection',() async {
    await reject();
    await expectLater(approve(),throwsStateError);
    expect(source.writes,1);
  });
}
