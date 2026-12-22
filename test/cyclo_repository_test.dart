import 'package:cyclo_recycle_tracker/models/user.dart';
import 'package:cyclo_recycle_tracker/services/in_memory_cyclo_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('InMemoryCycloRepository', () {
    late InMemoryCycloRepository repository;

    setUp(() {
      repository = InMemoryCycloRepository();
    });

    test('seeds the admin review queue and original Glass rate', () {
      expect(repository.records.where((record) => record.isPending).length, 2);
      expect(repository.materialRates['Glass'], 8);
      expect(repository.recordById('REC-2026-001')?.points, 720);
    });

    test('rejects a submission without photo evidence', () async {
      await expectLater(
        repository.createSubmission(
          userId: 'demo-aina',
          userName: 'Aina Rahman',
          material: 'Glass',
          weight: 1,
          estimatedPoints: 8,
          collectionPoint: 'Tzu Chi Recycling Centre - Sungai Chua',
          evidence: <int>[],
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('approves and credits a submission only once', () async {
      await repository.approveSubmission(
        recordId: 'REC-2026-001',
        verifiedBy: 'Cyclo Administrator',
        verifiedWeight: 90,
        verifiedMaterial: 'Glass',
      );

      final approved = repository.recordById('REC-2026-001')!;
      expect(approved.status, 'Approved');
      expect(approved.pointsCredited, isTrue);
      expect(approved.awardedPoints, 720);
      expect(approved.verifiedBy, 'Cyclo Administrator');
      expect(approved.verifiedAt, isNotNull);
      expect(repository.notifications.first.type, 'approved');

      await expectLater(
        repository.approveSubmission(
          recordId: 'REC-2026-001',
          verifiedBy: 'Cyclo Administrator',
          verifiedWeight: 90,
          verifiedMaterial: 'Glass',
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('rejects only with a reason and awards zero points', () async {
      await expectLater(
        repository.rejectSubmission(
          recordId: 'REC-2026-002',
          verifiedBy: 'Cyclo Administrator',
          reason: '   ',
        ),
        throwsA(isA<ArgumentError>()),
      );

      await repository.rejectSubmission(
        recordId: 'REC-2026-002',
        verifiedBy: 'Cyclo Administrator',
        reason: 'Blurry photo',
      );
      final rejected = repository.recordById('REC-2026-002')!;
      expect(rejected.status, 'Rejected');
      expect(rejected.pointsCredited, isFalse);
      expect(rejected.awardedPoints, 0);
      expect(rejected.rejectionReason, 'Blurry photo');
    });

    test('async read methods expose the seeded data', () async {
      expect(await repository.fetchRecords(), hasLength(4));
      expect(await repository.fetchCentres(), hasLength(2));
      expect(await repository.fetchMaterials(), hasLength(4));
      expect(await repository.fetchAdmins(), hasLength(1));
      expect(await repository.fetchRecordById('REC-2026-001'), isNotNull);
      expect(await repository.fetchMaterialByName('Glass'), isNotNull);
    });

    test('seeds matching demo users for the sample record foreign keys', () {
      expect(repository.users.map((user) => user.username), containsAll([
        'demo-aina',
        'demo-hafiz',
        'demo-sara',
        'demo-amir',
      ]));
    });

    test('editing an approved record reverses and recalculates its contribution', () async {
      await repository.updateSubmission(
        recordId: 'REC-2026-003',
        verifiedBy: 'Cyclo Administrator',
        material: 'Glass',
        verifiedWeight: 2,
        collectionPoint: 'Tzu Chi Recycling Centre - Sungai Chua',
        status: 'Approved',
        rejectionReason: '',
        adminNotes: 'Adjusted after review',
      );
      final edited = repository.recordById('REC-2026-003')!;
      expect(edited.pointsCredited, isTrue);
      expect(edited.awardedPoints, 16);
      expect(edited.effectiveWeight, 2);

      await repository.updateSubmission(
        recordId: 'REC-2026-003',
        verifiedBy: 'Cyclo Administrator',
        material: 'Glass',
        verifiedWeight: 2,
        collectionPoint: 'Tzu Chi Recycling Centre - Sungai Chua',
        status: 'Rejected',
        rejectionReason: 'Scale reading mismatch',
        adminNotes: 'Reversed after recheck',
      );
      expect(edited.status, 'Rejected');
      expect(edited.pointsCredited, isFalse);
      expect(edited.awardedPoints, 0);
    });

    test('deleting an approved record removes its credited contribution', () async {
      final before = repository.records
          .where((record) => record.isApproved && record.pointsCredited)
          .fold<int>(0, (sum, record) => sum + record.effectivePoints);
      await repository.deleteSubmission('REC-2026-003', deletedBy: 'Cyclo Administrator');
      final after = repository.records
          .where((record) => record.isApproved && record.pointsCredited)
          .fold<int>(0, (sum, record) => sum + record.effectivePoints);
      expect(after, 0);
      expect(after, lessThan(before));
      expect(repository.notifications.first.type, 'deleted');
    });

    test('notifications can be marked read and deleted', () async {
      await repository.approveSubmission(
        recordId: 'REC-2026-001',
        verifiedBy: 'Cyclo Administrator',
        verifiedWeight: 90,
        verifiedMaterial: 'Glass',
      );
      final notification = repository.notifications.first;
      await repository.markNotificationRead(notification.id);
      expect(notification.isRead, isTrue);
      await repository.deleteNotification(notification.id);
      expect(repository.notifications, isEmpty);
    });

    test('user records remain separated by user ID', () async {
      await repository.createUser(const CycloUser(
        fullName: 'Syafiq',
        username: 'syafiq',
        email: 'syafiq@example.test',
        password: 'demo-password',
      ));
      await repository.createSubmission(
        userId: 'syafiq',
        userName: 'Syafiq',
        material: 'Glass',
        weight: 2,
        estimatedPoints: 16,
        collectionPoint: 'Tzu Chi Recycling Centre - Sungai Chua',
        evidence: <int>[1, 2, 3],
      );
      final userRecords = repository.recordsForUser('syafiq');
      expect(userRecords, hasLength(1));
      expect(userRecords.single.material, 'Glass');
      expect(userRecords.single.status, 'Pending');
    });
  });
}
