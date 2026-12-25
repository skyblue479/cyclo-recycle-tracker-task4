import 'dart:async';

import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:cyclo_recycle_tracker/services/firestore_user_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> profileData() => {
  'full_name': 'Alice Example',
  'username': 'alice',
  'username_normalized': 'alice',
  'email': 'alice@example.com',
  'earned_points': 100,
  'spent_points': 30,
  'available_points': 70,
};

class FakeUserSource implements FirestoreCatalogueSource, FirestoreUserSource {
  @override
  String? currentUid = 'alice';
  final changes = StreamController<String?>.broadcast(sync: true);
  CatalogueDocument? document = CatalogueDocument('alice', profileData());
  Completer<void>? gate;
  Object? failure;
  int reads = 0;

  @override
  Stream<String?> get uidChanges => changes.stream;

  void logout() {
    currentUid = null;
    changes.add(null);
  }

  @override
  Future<List<CatalogueDocument>> readCollection(String collection) async => [];

  @override
  Future<CatalogueDocument?> readOwnProfile(String uid) async {
    if (uid != currentUid) throw StateError('Owner mismatch');
    reads++;
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
    return document;
  }
}

void main() {
  test('D5.1-01 maps authoritative wallet and password-free profile', () {
    final p = FirestoreUserMapper.profile('alice', profileData());
    expect(p.uid, 'alice');
    expect(p.wallet.earnedPoints, 100);
    expect(p.wallet.spentPoints, 30);
    expect(p.wallet.availablePoints, 70);
    expect(p.legacyUser.uid, 'alice');
    expect(p.legacyUser.password, isEmpty);
  });

  test('D5.1-02 rejects invalid and missing wallet counters', () {
    for (final value in [-1, '70', 70.5, null]) {
      expect(() => FirestoreUserMapper.profile('alice',
          {...profileData(), 'available_points': value}), throwsFormatException);
    }
  });

  test('D5.1-03 rejects inconsistent wallet totals', () {
    expect(() => FirestoreUserMapper.profile('alice',
        {...profileData(), 'available_points': 100}), throwsFormatException);
  });

  test('D5.1-04 rejects invalid profile normalization', () {
    expect(() => FirestoreUserMapper.profile('alice',
        {...profileData(), 'username_normalized': 'someone'}), throwsFormatException);
  });

  group('Owner repository', () {
    late FakeUserSource source;
    late FirestoreCycloRepository repo;

    setUp(() {
      source = FakeUserSource();
      repo = FirestoreCycloRepository.withSource(source);
    });

    tearDown(() async {
      repo.dispose();
      await source.changes.close();
    });

    test('D5.1-05 owner profile only and no default wallet', () async {
      expect(repo.wallet, isNull);
      expect(repo.users, isEmpty);
      final profile = await repo.refreshOwnProfile();
      expect(profile.uid, repo.sessionUid);
      expect(repo.wallet!.availablePoints, 70);
      expect(repo.users.single.uid, 'alice');
      expect(repo.isProfileLoading, false);
      expect(repo.profileError, isNull);
    });

    test('D5.1-06 coalesces concurrent profile refresh', () async {
      final a = repo.refreshOwnProfile();
      final b = repo.refreshOwnProfile();
      expect(identical(a, b), true);
      await Future.wait([a, b]);
      expect(source.reads, 1);
    });

    test('D5.1-07 missing profile clears previous wallet', () async {
      await repo.refreshOwnProfile();
      source.document = null;
      await expectLater(repo.refreshOwnProfile(), throwsStateError);
      expect(repo.wallet, isNull);
      expect(repo.users, isEmpty);
      expect(repo.profileError, isA<StateError>());
    });

    test('D5.1-08 wrong document owner denied', () async {
      source.document = CatalogueDocument('bob', profileData());
      await expectLater(repo.refreshOwnProfile(), throwsStateError);
      expect(repo.currentProfile, isNull);
    });

    test('D5.1-09 failed refresh clears stale wallet and can retry', () async {
      await repo.refreshOwnProfile();
      source.failure = StateError('offline');
      await expectLater(repo.refreshOwnProfile(), throwsStateError);
      expect(repo.wallet, isNull);
      expect(repo.profileError, same(source.failure));
      source.failure = null;
      await repo.refreshOwnProfile();
      expect(repo.wallet!.availablePoints, 70);
      expect(repo.profileError, isNull);
    });

    test('D5.1-10 logout blocks in-flight profile result', () async {
      source.gate = Completer<void>();
      final pending = repo.refreshOwnProfile();
      final rejected = expectLater(pending, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      source.logout();
      source.gate!.complete();
      await rejected;
      expect(repo.currentProfile, isNull);
      expect(repo.wallet, isNull);
      expect(repo.users, isEmpty);
    });

    test('D5.1-11 explicit invalidation clears loaded profile', () async {
      await repo.refreshOwnProfile();
      repo.invalidateSession();
      expect(repo.wallet, isNull);
      expect(repo.users, isEmpty);
      expect(() => repo.refreshOwnProfile(), throwsStateError);
    });
  });
}
