import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:cyclo_recycle_tracker/services/firestore_redemption_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> redemptionData({String id = 'R1', int day = 25}) {
  final date = DateTime.utc(2026, 12, day);
  return {
    'user_id': 'alice',
    'voucher_id': 'VCH-001',
    'voucher_name': 'Original voucher',
    'merchant': 'Demo merchant',
    'points_spent': 200,
    'code': 'DEMO-$id',
    'redeemed_at': Timestamp.fromDate(date),
    'expires_at': Timestamp.fromDate(date.add(const Duration(days: 30))),
    'operation_id': 'OP-$id',
  };
}

class FakeRedemptionSource implements FirestoreCatalogueSource, FirestoreRedemptionSource {
  @override
  String? currentUid = 'alice';
  final changes = StreamController<String?>.broadcast(sync: true);
  List<CatalogueDocument> docs = [CatalogueDocument('R1', redemptionData())];
  Object? failure;
  Completer<void>? gate;
  int reads = 0;

  @override
  Stream<String?> get uidChanges => changes.stream;

  @override
  Future<List<CatalogueDocument>> readCollection(String collection) async => [];

  @override
  Future<List<CatalogueDocument>> readOwnRedemptions(String uid) async {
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
  test('D5.4-01 maps historical cost and voucher snapshot', () {
    final r = FirestoreRedemptionMapper.redemption(
      'R1', redemptionData(), ownerUid: 'alice',
    );
    expect(r.id, 'R1');
    expect(r.userId, 'alice');
    expect(r.voucherId, 'VCH-001');
    expect(r.voucherName, 'Original voucher');
    expect(r.pointsSpent, 200);
    expect(r.code, 'DEMO-R1');
    expect(r.operationId, 'OP-R1');
  });

  test('D5.4-02 expiry boundary is inclusive', () {
    final r = FirestoreRedemptionMapper.redemption(
      'R1', redemptionData(), ownerUid: 'alice',
    );
    expect(r.isExpiredAt(r.expiresAt.subtract(const Duration(seconds: 1))), false);
    expect(r.isExpiredAt(r.expiresAt), true);
    expect(r.isExpiredAt(r.expiresAt.add(const Duration(seconds: 1))), true);
  });

  test('D5.4-03 rejects cross-user records', () {
    expect(() => FirestoreRedemptionMapper.redemption(
      'R1', redemptionData(), ownerUid: 'bob',
    ), throwsFormatException);
  });

  test('D5.4-04 rejects invalid points spent', () {
    for (final value in [0, -5, '200', 2.5, null]) {
      expect(() => FirestoreRedemptionMapper.redemption(
        'R1', {...redemptionData(), 'points_spent': value}, ownerUid: 'alice',
      ), throwsFormatException);
    }
  });

  test('D5.4-05 rejects invalid timestamps and expiry order', () {
    final data = redemptionData();
    for (final patch in [
      {'redeemed_at': 'today'},
      {'expires_at': null},
      {'expires_at': data['redeemed_at']},
    ]) {
      expect(() => FirestoreRedemptionMapper.redemption(
        'R1', {...data, ...patch}, ownerUid: 'alice',
      ), throwsFormatException);
    }
  });

  test('D5.4-06 rejects missing code or operation ID', () {
    for (final key in ['code', 'operation_id']) {
      expect(() => FirestoreRedemptionMapper.redemption(
        'R1', {...redemptionData(), key: ''}, ownerUid: 'alice',
      ), throwsFormatException);
    }
  });

  group('Owner redemption repository', () {
    late FakeRedemptionSource source;
    late FirestoreCycloRepository repo;

    setUp(() {
      source = FakeRedemptionSource();
      repo = FirestoreCycloRepository.withSource(source);
    });

    tearDown(() async {
      repo.dispose();
      await source.changes.close();
    });

    test('D5.4-07 loads owner history, newest first', () async {
      source.docs = [
        CatalogueDocument('OLD', redemptionData(id: 'OLD', day: 24)),
        CatalogueDocument('NEW', redemptionData(id: 'NEW', day: 25)),
      ];
      final items = await repo.fetchOwnRedemptions();
      expect(items.map((r) => r.id), ['NEW', 'OLD']);
      expect(repo.isRedemptionLoaded, true);
      expect(repo.redemptionError, isNull);
      expect(repo.wallet, isNull); // history never manufactures wallet balance
      expect(() => items.clear(), throwsUnsupportedError);
    });

    test('D5.4-08 empty history is a valid loaded state', () async {
      expect(repo.isRedemptionLoaded, false);
      source.docs = [];
      await repo.refreshOwnRedemptions();
      expect(repo.isRedemptionLoaded, true);
      expect(repo.redemptions, isEmpty);
      expect(repo.isRedemptionLoading, false);
    });

    test('D5.4-09 rejects duplicate redemption operation or code', () async {
      for (final key in ['operation_id', 'code']) {
        source.docs = [
          CatalogueDocument('R1', redemptionData()),
          CatalogueDocument('R2', {
            ...redemptionData(id: 'R2'), key: redemptionData()[key],
          }),
        ];
        await expectLater(repo.refreshOwnRedemptions(), throwsFormatException);
        expect(repo.redemptions, isEmpty);
        expect(repo.isRedemptionLoaded, false);
      }
    });

    test('D5.4-10 foreign document clears previously loaded data', () async {
      await repo.refreshOwnRedemptions();
      source.docs = [
        CatalogueDocument('R2', {...redemptionData(), 'user_id': 'bob'}),
      ];
      await expectLater(repo.refreshOwnRedemptions(), throwsFormatException);
      expect(repo.redemptions, isEmpty);
      expect(repo.redemptionError, isA<FormatException>());
    });

    test('D5.4-11 failed refresh clears cache and retry succeeds', () async {
      await repo.refreshOwnRedemptions();
      source.failure = StateError('Offline');
      await expectLater(repo.refreshOwnRedemptions(), throwsStateError);
      expect(repo.redemptions, isEmpty);
      expect(repo.redemptionError, same(source.failure));
      source.failure = null;
      await repo.refreshOwnRedemptions();
      expect(repo.redemptions.length, 1);
      expect(repo.redemptionError, isNull);
    });

    test('D5.4-12 concurrent reads coalesce and logout blocks stale results', () async {
      source.gate = Completer<void>();
      final a = repo.refreshOwnRedemptions();
      final b = repo.refreshOwnRedemptions();
      expect(identical(a, b), true);
      final rejected = expectLater(a, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      expect(source.reads, 1);
      source.logout();
      source.gate!.complete();
      await rejected;
      expect(repo.redemptions, isEmpty);
      expect(repo.isRedemptionLoaded, false);
    });

    test('D5.4-13 explicit invalidation clears loaded redemptions', () async {
      await repo.refreshOwnRedemptions();
      repo.invalidateSession();
      expect(repo.redemptions, isEmpty);
      expect(repo.sessionActive, false);
      expect(() => repo.refreshOwnRedemptions(), throwsStateError);
    });
  });
}
