import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'firestore_verification_write_test.dart' show FakeVerificationWriter, recordId;

class FakeAdjustmentWriter extends FakeVerificationWriter
    implements FirestoreRecordAdjustmentWriter {
  int adjustments = 0;

  @override
  Future<void> writeRecordAdjustment(String uid, String id, String op, {
    required bool delete, String? status, String? materialId, String? centreId,
    double? weight, String? rejectionReason, String? adminNotes,
  }) async {
    if (uid != currentUid || !active) throw StateError('Admin denied.');
    if (writeFailure != null) throw writeFailure!;
    final old = docs.records.singleWhere((d) => d.id == id).data;
    if (old['is_deleted'] == true) throw StateError('Already deleted.');
    final oldCredit = old['points_credited'] == true ? old['awarded_points'] as int : 0;
    var newCredit = 0;
    final time = Timestamp.fromDate(DateTime.utc(2026, 12, 26));
    final patch = <String, dynamic>{'last_operation_id':op,'updated_at':time};
    if (delete) {
      patch.addAll({'is_deleted':true,'points_credited':false,
        'deleted_by':uid,'deleted_at':time});
    } else {
      final m = seed.singleWhere((d) => d['id'] == materialId)['data'] as Map;
      final c = seed.singleWhere((d) => d['id'] == centreId)['data'] as Map;
      int? rate;
      if (status == 'APPROVED') {
        if (old['evidence_path'] == null) throw StateError('Evidence missing.');
        rate = (old['status']=='APPROVED' && old['verified_material_id']==materialId
            ? old['points_per_kg_at_verification'] : m['points_per_kg']) as int;
        newCredit = (weight! * rate).round();
      }
      patch.addAll({'status':status,'verified_material_id':materialId,
        'verified_material_name':m['name'],'verified_centre_id':centreId,
        'verified_centre_name':c['name'],'verified_weight_kg':weight,
        'points_per_kg_at_verification':rate,'awarded_points':newCredit,
        'points_credited':status=='APPROVED','rejection_reason':rejectionReason,
        'admin_notes':adminNotes,'verified_by':uid,'verified_at':time});
    }
    final delta = newCredit - oldCredit;
    var users = docs.users;
    if (delta != 0) {
      users = docs.users.map((d) {
        if (d.id != old['user_id']) return d;
        final available = (d.data['available_points'] as int) + delta;
        if (available < 0) throw StateError('Insufficient points.');
        return CatalogueDocument(d.id,{...d.data,'available_points':available,
          'earned_points':(d.data['earned_points'] as int)+delta,'last_operation_id':op});
      }).toList();
    }
    docs = AdminDirectoryDocuments(users:users,admins:docs.admins,
      records:docs.records.map((d)=>d.id==id?CatalogueDocument(id,{...old,...patch}):d).toList());
    notices = [...notices,CatalogueDocument(op,{
      'recipient_uid':old['user_id'],'title':delete?'Submission deleted':'Submission updated',
      'message':delete?'Your recycling submission has been removed.':
          'Your recycling submission has been updated.',
      'type':delete?'deleted':'updated','created_at':time,'created_by':uid,
      'record_id':id,'operation_id':op,'previous_award':oldCredit,
      'new_award':newCredit,'points_delta':delta,'previous_status':old['status'],
      'new_status':delete?'DELETED':status,
    })];
    adjustments++;
    if (failReadback) directoryFailure=StateError('Readback unavailable.');
  }

  @override
  Future<AdminDirectoryDocuments> readAdminDirectory(String uid) async {
    final all = await super.readAdminDirectory(uid);
    return AdminDirectoryDocuments(users:all.users,admins:all.admins,
      records:all.records.where((d)=>d.data['is_deleted']==false).toList());
  }
}

void main() {
  late FakeAdjustmentWriter source;
  late FirestoreCycloRepository repo;
  final centre = 'Tzu Chi Recycling Centre - Sungai Chua';
  Future<void> approve()=>repo.approveSubmission(recordId:recordId,
      verifiedBy:'Untrusted label',verifiedWeight:2,verifiedMaterial:'Plastic');
  Future<void> edit({double weight=3,String material='Plastic',
      String status='Approved',String reason='',String notes='Correction',
      String? selectedCentre})=>repo.updateSubmission(
        recordId:recordId,verifiedBy:'Untrusted label',material:material,
        verifiedWeight:weight,collectionPoint:selectedCentre??centre,
        status:status,rejectionReason:reason,adminNotes:notes);
  Future<void> remove()=>repo.deleteSubmission(recordId,deletedBy:'Untrusted label');
  int balance()=>repo.adminDirectory!.users.singleWhere((u)=>u.uid=='alice').wallet.availablePoints;
  setUp((){
    source=FakeAdjustmentWriter();
    repo=FirestoreCycloRepository.withSource(source,adminScope:true);
  });
  tearDown(() async {
    repo.dispose();
    await source.roles.close();
    await source.uids.close();
  });

  test('D7.6-01 approved increase credits difference using historical rate',() async {
    await approve();
    final row=source.seed.singleWhere((d)=>d['id']=='MAT-001');
    (row['data'] as Map)['points_per_kg']=12;
    await edit();
    expect(balance(),100);
    expect(repo.adminDirectory!.records.single.awardedPoints,30);
    expect(source.docs.records.single.data['points_per_kg_at_verification'],10);
    expect(source.notices.last.data['points_delta'],10);
    expect(source.notices.last.data['created_by'],'admin-uid');
  });

  test('D7.6-02 decrease debits only difference',() async {
    await approve();
    await edit(weight:1.5);
    expect(balance(),85);
    expect(source.notices.last.data['points_delta'],-5);
  });

  test('D7.6-03 changed material uses current rate',() async {
    await approve();
    await edit(material:'Paper',weight:2);
    expect(balance(),80);
    expect(repo.adminDirectory!.records.single.awardedPoints,10);
  });

  test('D7.6-04 rejected correction reverses credit',() async {
    await approve();
    await edit(status:'Rejected',reason:'Incorrect weight');
    expect(balance(),70);
    expect(repo.adminDirectory!.records.single.status,'REJECTED');
    expect(repo.adminDirectory!.records.single.awardedPoints,0);
  });

  test('D7.6-05 soft deletion hides record while retaining original award',() async {
    await approve();
    await remove();
    expect(balance(),70);
    expect(repo.adminDirectory!.records,isEmpty);
    final saved=source.docs.records.single.data;
    expect(saved['is_deleted'],true);
    expect(saved['awarded_points'],20);
    expect(saved['points_credited'],false);
    expect(saved['deleted_by'],'admin-uid');
    await expectLater(remove(),throwsStateError);
    expect(source.adjustments,1);
  });

  test('D7.6-06 pending deletion has no wallet delta',() async {
    await remove();
    expect(balance(),70);
    expect(source.notices.last.data['points_delta'],0);
  });

  test('D7.6-07 insufficient balance rejects reversal',() async {
    await approve();
    source.docs=AdminDirectoryDocuments(users:source.docs.users.map((u)=>
      u.id=='alice'?CatalogueDocument(u.id,{...u.data,'available_points':5,'spent_points':115}):u
    ).toList(),admins:source.docs.admins,records:source.docs.records);
    await expectLater(remove(),throwsStateError);
    expect(source.docs.records.single.data['is_deleted'],false);
    expect(source.adjustments,0);
  });

  test('D7.6-08 evidence-less record cannot be approved by correction',() async {
    source.removeEvidence();
    await expectLater(edit(),throwsStateError);
    expect(source.adjustments,0);
  });

  test('D7.6-09 invalid status weight reason and catalogue rejected',() async {
    await expectLater(edit(status:'Other'),throwsArgumentError);
    await expectLater(edit(weight:0),throwsArgumentError);
    await expectLater(edit(status:'Rejected'),throwsArgumentError);
    await expectLater(edit(notes:List.filled(1001,'x').join()),throwsArgumentError);
    await expectLater(edit(selectedCentre:'Missing'),throwsStateError);
    expect(source.adjustments,0);
  });

  test('D7.6-10 normal scope cannot mutate',() async {
    final normal=FirestoreCycloRepository.withSource(source);
    try {
      await expectLater(normal.deleteSubmission(recordId,deletedBy:'admin'),throwsUnsupportedError);
    } finally {normal.dispose();}
    expect(source.adjustments,0);
  });

  test('D7.6-11 committed adjustment survives readback failure',() async {
    await approve();
    source.failReadback=true;
    await edit();
    expect(source.adjustments,1);
    expect(repo.adminDirectoryError,isA<StateError>());
    source.directoryFailure=null;
    await repo.refreshAdminDirectory();
    expect(balance(),100);
  });

  test('D7.6-12 separate corrections produce distinct immutable audit IDs',() async {
    await approve();
    await edit();
    await edit(weight:4);
    final ids=source.notices.where((n)=>n.id.startsWith('ADJ-')).map((n)=>n.id).toSet();
    expect(ids.length,2);
    expect(balance(),110);
    expect(source.docs.records.single.data['submitted_weight_kg'],2.5);
  });
}
