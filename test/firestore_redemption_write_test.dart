import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'firestore_redemption_history_test.dart' show FakeRedemptionSource;
import 'firestore_user_profile_test.dart' show profileData;

class FakeRedemptionWriter extends FakeRedemptionSource
    implements FirestoreUserSource, FirestoreRedemptionWriter {
  Map<String,dynamic> profile = {...profileData(),
    'available_points':500,'earned_points':600,'spent_points':100};
  int writes=0;
  int cost=200;
  bool active=true;
  bool failReadback=false;
  Object? writeFailure;

  FakeRedemptionWriter() { docs=[]; }

  @override
  Future<CatalogueDocument?> readOwnProfile(String uid) async {
    if(uid!=currentUid) throw StateError('Owner mismatch.');
    if(failReadback) throw StateError('Profile unavailable.');
    return CatalogueDocument(uid,Map.of(profile));
  }

  @override
  Future<void> writeRedemption(String uid,String op,{
    required String voucherId,required int expectedPointsCost,
  }) async {
    if(uid!=currentUid) throw StateError('Owner mismatch.');
    if(writeFailure!=null) throw writeFailure!;
    for(final existing in docs){
      if(existing.id!=op) continue;
      if(existing.data['user_id']==uid && existing.data['voucher_id']==voucherId &&
          existing.data['points_spent']==expectedPointsCost) {
        return;
      }
      throw StateError('Operation conflict.');
    }
    if(!active||voucherId!='VCH-001'||expectedPointsCost!=cost) {
      throw StateError('Voucher unavailable or changed.');
    }
    final balance=profile['available_points'] as int;
    if(balance<cost) throw StateError('Insufficient points.');
    final now=DateTime.utc(2026,12,26);
    profile={...profile,'available_points':balance-cost,
      'spent_points':(profile['spent_points'] as int)+cost,'last_operation_id':op};
    docs=[...docs,CatalogueDocument(op,{
      'user_id':uid,'voucher_id':voucherId,'voucher_name':'Demo voucher',
      'merchant':'Demo merchant','points_spent':cost,'code':op,
      'redeemed_at':Timestamp.fromDate(now),
      'expires_at':Timestamp.fromDate(now.add(const Duration(days:30))),
      'operation_id':op,
    })];
    writes++;
  }
}

void main(){
  late FakeRedemptionWriter source;
  late FirestoreCycloRepository repo;
  Future<String> redeem({String? op,String voucher='VCH-001',int cost=200}) =>
      repo.redeemVoucher(voucherId:voucher,expectedPointsCost:cost,
        operationId:op??repo.newRedemptionOperationId());
  setUp((){
    source=FakeRedemptionWriter();
    repo=FirestoreCycloRepository.withSource(source);
  });
  tearDown(() async {
    repo.dispose();
    await source.changes.close();
  });

  test('D7.7-01 redemption debits available, increases spent and refreshes history',() async {
    final id=await redeem();
    expect(id,matches(r'^RDM-[a-f0-9]{32}$'));
    expect(repo.wallet!.availablePoints,300);
    expect(repo.wallet!.earnedPoints,600);
    expect(repo.wallet!.spentPoints,300);
    final saved=repo.redemptions.single;
    expect(saved.id,id);
    expect(saved.code,id);
    expect(saved.operationId,id);
    expect(saved.pointsSpent,200);
    expect(saved.expiresAt.difference(saved.redeemedAt),const Duration(days:30));
  });

  test('D7.7-02 same operation retry cannot debit twice',() async {
    final op=repo.newRedemptionOperationId();
    await redeem(op:op);
    await redeem(op:op);
    expect(source.writes,1);
    expect(repo.wallet!.availablePoints,300);
    expect(repo.redemptions.length,1);
  });

  test('D7.7-03 reused ID with conflicting voucher or cost denied',() async {
    final op=await redeem();
    await expectLater(redeem(op:op,cost:300),throwsStateError);
    await expectLater(redeem(op:op,voucher:'VCH-002'),throwsStateError);
    expect(source.writes,1);
  });

  test('D7.7-04 distinct purchases cannot overspend',() async {
    await redeem();
    await redeem();
    await expectLater(redeem(),throwsStateError);
    expect(repo.wallet!.availablePoints,100);
    expect(source.writes,2);
  });

  test('D7.7-05 exact balance reaches zero',() async {
    source.cost=500;
    await redeem(cost:500);
    expect(repo.wallet!.availablePoints,0);
    expect(repo.wallet!.spentPoints,600);
  });

  test('D7.7-06 stale price or inactive voucher fails before debit',() async {
    source.cost=250;
    await expectLater(redeem(),throwsStateError);
    source.active=false;
    await expectLater(redeem(cost:250),throwsStateError);
    expect(source.writes,0);
    expect(source.profile['available_points'],500);
  });

  test('D7.7-07 invalid inputs denied',() async {
    await expectLater(redeem(op:'bad'),throwsArgumentError);
    await expectLater(redeem(voucher:'a/b'),throwsArgumentError);
    await expectLater(redeem(cost:0),throwsArgumentError);
    expect(source.writes,0);
  });

  test('D7.7-08 failed write preserves wallet and receipt history',() async {
    await repo.refreshOwnProfile();
    source.writeFailure=StateError('Write failed.');
    await expectLater(redeem(),throwsStateError);
    expect(repo.wallet!.availablePoints,500);
    expect(source.docs,isEmpty);
  });

  test('D7.7-09 committed debit survives readback failure',() async {
    source.failReadback=true;
    final op=await redeem();
    expect(source.writes,1);
    expect(repo.profileError,isA<StateError>());
    expect(repo.redemptions.single.id,op);
    source.failReadback=false;
    await repo.refreshOwnProfile();
    expect(repo.wallet!.availablePoints,300);
  });

  test('D7.7-10 persistent wallet and history reload in new repository',() async {
    final op=await redeem();
    final fresh=FirestoreCycloRepository.withSource(source);
    try {
      await fresh.refreshOwnProfile();
      await fresh.refreshOwnRedemptions();
      expect(fresh.wallet!.availablePoints,300);
      expect(fresh.redemptions.single.id,op);
    } finally { fresh.dispose(); }
  });

  test('D7.7-11 session invalidation blocks redemption',() async {
    final op=repo.newRedemptionOperationId();
    source.logout();
    await expectLater(redeem(op:op),throwsStateError);
    expect(source.writes,0);
  });

  test('D7.7-12 concurrent same-operation calls create one receipt',() async {
    final op=repo.newRedemptionOperationId();
    await Future.wait([redeem(op:op),redeem(op:op)]);
    expect(source.writes,1);
    expect(repo.wallet!.availablePoints,300);
    expect(repo.redemptions.length,1);
  });
}
