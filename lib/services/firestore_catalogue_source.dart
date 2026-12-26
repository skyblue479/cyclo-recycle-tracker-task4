import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class CatalogueDocument {
  final String id;
  final Map<String, dynamic> data;
  const CatalogueDocument(this.id, this.data);
}

/// Narrow injectable data source for the first read-only repository slice.
abstract interface class FirestoreCatalogueSource {
  String? get currentUid;
  Stream<String?> get uidChanges;
  Future<List<CatalogueDocument>> readCollection(String collection);
}

/// Separate capability keeps catalogue-only test sources compatible.
abstract interface class FirestoreUserSource {
  Future<CatalogueDocument?> readOwnProfile(String uid);
}

abstract interface class FirestoreRecordSource {
  Future<List<CatalogueDocument>> readOwnRecords(String uid);
}

class NotificationDocuments {
  final List<CatalogueDocument> personal;
  final List<CatalogueDocument> broadcasts;
  final List<CatalogueDocument> states;
  const NotificationDocuments({
    required this.personal, required this.broadcasts, required this.states,
  });
}

abstract interface class FirestoreNotificationSource {
  Future<NotificationDocuments> readOwnNotifications(String uid);
}

abstract interface class FirestoreRedemptionSource {
  Future<List<CatalogueDocument>> readOwnRedemptions(String uid);
}

/// Role checks are server-backed; a requested admin scope is not a privilege.
abstract interface class FirestoreAdminRoleSource {
  Future<bool> readActiveAdminRole(String uid);
  Stream<bool> watchActiveAdminRole(String uid);
}

class AdminDirectoryDocuments {
  final List<CatalogueDocument> users;
  final List<CatalogueDocument> admins;
  final List<CatalogueDocument> records;

  const AdminDirectoryDocuments({
    required this.users, required this.admins, required this.records,
  });
}

abstract interface class FirestoreAdminDirectorySource {
  Future<AdminDirectoryDocuments> readAdminDirectory(String uid);
}

abstract interface class FirestoreAdminNotificationSource {
  Future<List<CatalogueDocument>> readSystemNotifications(String uid);
}

abstract interface class FirestoreNotificationStateWriter {
  Future<void> writeOwnNotificationState(
    String uid, String notificationId, {required bool hide}
  );
}

enum CatalogueMutation { create, update, deactivate }

abstract interface class FirestoreCatalogueWriter {
  Future<void> writeCatalogueItem(
    String uid, String collection, String id, CatalogueMutation mutation,
    Map<String, dynamic> fields,
  );
}

abstract interface class FirestoreAnnouncementWriter {
  Future<void> writeAnnouncement(String uid, String operationId,
      {required String title, required String message});
}

abstract interface class FirestoreSubmissionWriter {
  Future<void> writePendingSubmission(String uid, String recordId, {
    required String materialId, required String centreId, required double weight,
  });
}

abstract interface class FirestoreVerificationWriter {
  Future<void> writeInitialVerification(String uid, String recordId, {
    String? materialId, double? weight, String? rejectionReason,
  });
}

abstract interface class FirestoreRecordAdjustmentWriter {
  Future<void> writeRecordAdjustment(String uid, String recordId, String operationId, {
    required bool delete, String? status, String? materialId, String? centreId,
    double? weight, String? rejectionReason, String? adminNotes,
  });
}

abstract interface class FirestoreRedemptionWriter {
  Future<void> writeRedemption(String uid, String operationId, {
    required String voucherId, required int expectedPointsCost,
  });
}

class FirebaseCatalogueSource implements FirestoreCatalogueSource,
    FirestoreUserSource, FirestoreRecordSource, FirestoreNotificationSource,
    FirestoreRedemptionSource, FirestoreAdminRoleSource,
    FirestoreAdminDirectorySource, FirestoreAdminNotificationSource,
    FirestoreNotificationStateWriter, FirestoreCatalogueWriter,
    FirestoreAnnouncementWriter, FirestoreSubmissionWriter,
    FirestoreVerificationWriter, FirestoreRecordAdjustmentWriter,
    FirestoreRedemptionWriter {
  FirebaseCatalogueSource({FirebaseAuth? auth, FirebaseFirestore? firestore})
      : _auth = auth ?? FirebaseAuth.instance,
        _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  @override
  String? get currentUid => _auth.currentUser?.uid;

  @override
  Stream<String?> get uidChanges =>
      _auth.authStateChanges().map((user) => user?.uid);

  @override
  Future<List<CatalogueDocument>> readCollection(String collection) async {
    if (!const ['materials', 'recycling_centres', 'vouchers'].contains(collection)) {
      throw ArgumentError('Not a catalogue collection.');
    }
    final snapshot = await _db.collection(collection).get(
      const GetOptions(source: Source.server),
    );
    if (snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) {
      throw StateError('Server-confirmed catalogue required.');
    }
    return snapshot.docs
        .map((doc) => CatalogueDocument(doc.id, doc.data()))
        .toList(growable: false);
  }

  @override
  Future<CatalogueDocument?> readOwnProfile(String uid) async {
    if (currentUid != uid || uid.isEmpty || uid.contains('/')) {
      throw StateError('Only the current user profile can be read.');
    }
    final snapshot = await _db.collection('users').doc(uid).get(
      const GetOptions(source: Source.server),
    );
    if (currentUid != uid || snapshot.metadata.isFromCache ||
        snapshot.metadata.hasPendingWrites) {
      throw StateError('Server-confirmed profile for current session required.');
    }
    final data = snapshot.data();
    return data == null ? null : CatalogueDocument(snapshot.id, data);
  }

  @override
  Future<List<CatalogueDocument>> readOwnRecords(String uid) async {
    if (currentUid != uid || uid.isEmpty || uid.contains('/')) {
      throw StateError('Only the current user records can be read.');
    }
    final snapshot = await _db.collection('records')
        .where('user_id', isEqualTo: uid)
        .where('is_deleted', isEqualTo: false)
        .orderBy('created_at', descending: true)
        .get(const GetOptions(source: Source.server));
    if (currentUid != uid || snapshot.metadata.isFromCache ||
        snapshot.metadata.hasPendingWrites) {
      throw StateError('Server-confirmed records for current session required.');
    }
    return snapshot.docs
        .map((doc) => CatalogueDocument(doc.id, doc.data()))
        .toList(growable: false);
  }

  @override
  Future<NotificationDocuments> readOwnNotifications(String uid) async {
    if (currentUid != uid || uid.isEmpty || uid.contains('/')) {
      throw StateError('Only current user notifications can be read.');
    }
    const options = GetOptions(source: Source.server);
    final notifications = _db.collection('notifications');
    final results = await Future.wait([
      notifications.where('recipient_uid', isEqualTo: uid)
          .orderBy('created_at', descending: true).get(options),
      notifications.where('recipient_uid', isNull: true)
          .orderBy('created_at', descending: true).get(options),
      _db.collection('users').doc(uid).collection('notification_states')
          .get(options),
    ]);
    if (currentUid != uid || results.any((snapshot) =>
        snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites)) {
      throw StateError('Server-confirmed notifications required.');
    }
    List<CatalogueDocument> convert(QuerySnapshot<Map<String, dynamic>> snap) =>
        snap.docs.map((doc) => CatalogueDocument(doc.id, doc.data())).toList();
    return NotificationDocuments(
      personal: convert(results[0]), broadcasts: convert(results[1]),
      states: convert(results[2]),
    );
  }

  @override
  Future<List<CatalogueDocument>> readOwnRedemptions(String uid) async {
    if (currentUid != uid || uid.isEmpty || uid.contains('/')) {
      throw StateError('Only current user redemptions can be read.');
    }
    final snapshot = await _db.collection('redemptions')
        .where('user_id', isEqualTo: uid)
        .orderBy('redeemed_at', descending: true)
        .get(const GetOptions(source: Source.server));
    if (currentUid != uid || snapshot.metadata.isFromCache ||
        snapshot.metadata.hasPendingWrites) {
      throw StateError('Server-confirmed redemptions required.');
    }
    return snapshot.docs
        .map((doc) => CatalogueDocument(doc.id, doc.data()))
        .toList(growable: false);
  }

  bool _validAdminRole(Map<String, dynamic>? data) {
    final name = data?['display_name'];
    return data?['is_active'] == true && name is String && name.trim().isNotEmpty;
  }

  void _requireRoleOwner(String uid) {
    if (currentUid != uid || uid.isEmpty || uid.contains('/')) {
      throw StateError('Admin role owner mismatch.');
    }
  }

  @override
  Future<bool> readActiveAdminRole(String uid) async {
    _requireRoleOwner(uid);
    final snapshot = await _db.collection('admins').doc(uid).get(
      const GetOptions(source: Source.server),
    );
    _requireRoleOwner(uid);
    if (snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) {
      throw StateError('Server-confirmed admin role required.');
    }
    return _validAdminRole(snapshot.data());
  }

  @override
  Stream<bool> watchActiveAdminRole(String uid) {
    _requireRoleOwner(uid);
    return _db.collection('admins').doc(uid)
        .snapshots(includeMetadataChanges: true)
        .where((snapshot) => !snapshot.metadata.isFromCache &&
            !snapshot.metadata.hasPendingWrites)
        .map((snapshot) =>
            currentUid == uid && _validAdminRole(snapshot.data()));
  }

  @override
  Future<AdminDirectoryDocuments> readAdminDirectory(String uid) async {
    _requireRoleOwner(uid);
    const options = GetOptions(source: Source.server);
    // Firestore rules independently require an active admin for these queries.
    final results = await Future.wait([
      _db.collection('users').get(options),
      _db.collection('admins').get(options),
      _db.collection('records').where('is_deleted', isEqualTo: false)
          .orderBy('created_at', descending: true).get(options),
    ]);
    _requireRoleOwner(uid);
    if (results.any((snap) =>
        snap.metadata.isFromCache || snap.metadata.hasPendingWrites)) {
      throw StateError('Server-confirmed admin directory required.');
    }
    List<CatalogueDocument> convert(QuerySnapshot<Map<String, dynamic>> snap) =>
        snap.docs.map((doc) => CatalogueDocument(doc.id, doc.data())).toList();
    return AdminDirectoryDocuments(
      users: convert(results[0]), admins: convert(results[1]),
      records: convert(results[2]),
    );
  }

  @override
  Future<List<CatalogueDocument>> readSystemNotifications(String uid) async {
    _requireRoleOwner(uid);
    final snapshot = await _db.collection('notifications')
        .orderBy('created_at', descending: true)
        .get(const GetOptions(source: Source.server));
    _requireRoleOwner(uid);
    if (snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) {
      throw StateError('Server-confirmed system notifications required.');
    }
    return snapshot.docs.map((doc) => CatalogueDocument(doc.id, doc.data()))
        .toList(growable: false);
  }

  @override
  Future<void> writeOwnNotificationState(
    String uid, String notificationId, {required bool hide}
  ) async {
    _requireRoleOwner(uid);
    if (notificationId.trim().isEmpty || notificationId.contains('/')) {
      throw ArgumentError('Invalid notification ID.');
    }
    final notice = _db.collection('notifications').doc(notificationId);
    final state = _db.collection('users').doc(uid)
        .collection('notification_states').doc(notificationId);
    // Online transaction preserves both flags when devices act concurrently.
    await _db.runTransaction<void>((transaction) async {
      _requireRoleOwner(uid);
      final notification = await transaction.get(notice);
      final data = notification.data();
      if (data == null || !data.containsKey('recipient_uid') ||
          (data['recipient_uid'] != null && data['recipient_uid'] != uid)) {
        throw StateError('Notification is not visible to this user.');
      }
      final previous = (await transaction.get(state)).data();
      final read = previous?['is_read'] ?? false;
      final hidden = previous?['is_hidden'] ?? false;
      if (read is! bool || hidden is! bool) {
        throw const FormatException('Invalid notification state.');
      }
      _requireRoleOwner(uid);
      transaction.set(state, {
        'is_read': read || !hide,
        'is_hidden': hidden || hide,
        'updated_at': FieldValue.serverTimestamp(),
      });
    });
    _requireRoleOwner(uid);
  }

  @override
  Future<void> writeCatalogueItem(
    String uid, String collection, String id, CatalogueMutation mutation,
    Map<String, dynamic> fields,
  ) async {
    _requireRoleOwner(uid);
    if (!const ['materials', 'recycling_centres'].contains(collection)) {
      throw ArgumentError('Unsupported writable catalogue collection.');
    }
    if (id.trim().isEmpty || id.contains('/') || id.length > 128) {
      throw ArgumentError('Invalid catalogue document ID.');
    }
    final ref = _db.collection(collection).doc(id);
    await _db.runTransaction<void>((transaction) async {
      _requireRoleOwner(uid);
      final snapshot = await transaction.get(ref);
      _requireRoleOwner(uid);
      if (mutation == CatalogueMutation.create) {
        if (snapshot.exists) throw StateError('Catalogue document already exists.');
        transaction.set(ref, {
          ...fields,
          'created_at': FieldValue.serverTimestamp(),
          'updated_at': FieldValue.serverTimestamp(),
        });
      } else {
        if (!snapshot.exists) throw StateError('Catalogue document not found.');
        transaction.update(ref, {
          if (mutation == CatalogueMutation.update) ...fields,
          if (mutation == CatalogueMutation.deactivate) 'is_active': false,
          'updated_at': FieldValue.serverTimestamp(),
        });
      }
    });
    // Once commit succeeds, a later session change does not undo that write.
  }

  @override
  Future<void> writeAnnouncement(String uid, String operationId,
      {required String title, required String message}) async {
    _requireRoleOwner(uid);
    if (!RegExp(r'^ANN-[a-f0-9]{32}$').hasMatch(operationId) ||
        title.trim().isEmpty || title.length > 120 ||
        message.trim().isEmpty || message.length > 2000) {
      throw ArgumentError('Invalid announcement.');
    }
    final role = _db.collection('admins').doc(uid);
    final ref = _db.collection('notifications').doc(operationId);
    await _db.runTransaction<void>((transaction) async {
      _requireRoleOwner(uid);
      final admin = await transaction.get(role);
      if (!_validAdminRole(admin.data())) {
        throw StateError('Active admin role required.');
      }
      final existing = await transaction.get(ref);
      _requireRoleOwner(uid);
      final fields = <String, dynamic>{
        'recipient_uid': null,
        'title': title,
        'message': message,
        'type': 'announcement',
        'record_id': null,
        'operation_id': operationId,
        'created_by': uid,
      };
      if (existing.exists) {
        final data = existing.data()!;
        if (fields.entries.every((entry) =>
            data.containsKey(entry.key) && data[entry.key] == entry.value) &&
            data['created_at'] is Timestamp) {
          return; // Same operation already committed; never overwrite it.
        }
        throw StateError('Announcement operation ID already used.');
      }
      transaction.set(ref, {
        ...fields,
        'created_at': FieldValue.serverTimestamp(),
      });
    });
  }

  /// D7.4 stages metadata only. Evidence upload/attachment is a later gate.
  @override
  Future<void> writePendingSubmission(String uid, String recordId, {
    required String materialId, required String centreId, required double weight,
  }) async {
    _requireRoleOwner(uid);
    bool validId(String id) => id.trim().isNotEmpty &&
        id.length <= 128 && !id.contains('/');
    if (!RegExp(r'^REC-[a-f0-9]{32}$').hasMatch(recordId) ||
        !validId(materialId) || !validId(centreId) ||
        !weight.isFinite || weight <= 0 || weight > 1000) {
      throw ArgumentError('Invalid pending submission.');
    }
    final profile = _db.collection('users').doc(uid);
    final material = _db.collection('materials').doc(materialId);
    final centre = _db.collection('recycling_centres').doc(centreId);
    final record = _db.collection('records').doc(recordId);
    await _db.runTransaction<void>((transaction) async {
      _requireRoleOwner(uid);
      final p = (await transaction.get(profile)).data();
      final m = (await transaction.get(material)).data();
      final c = (await transaction.get(centre)).data();
      _requireRoleOwner(uid);
      final rate = m?['points_per_kg'];
      final accepted = c?['accepted_material_ids'];
      final name = p?['full_name'];
      final materialName = m?['name'];
      final centreName = c?['name'];
      if (name is! String || name.trim().isEmpty ||
          materialName is! String || materialName.trim().isEmpty ||
          centreName is! String || centreName.trim().isEmpty ||
          m?['is_active'] != true || c?['is_active'] != true ||
          rate is! int || rate <= 0 || rate > 10000 ||
          accepted is! List || !accepted.contains(materialId)) {
        throw StateError('Profile or active catalogue reference is invalid.');
      }
      transaction.set(record, {
        'user_id': uid,
        'user_name_snapshot': name,
        'submitted_material_id': materialId,
        'submitted_material_name': materialName,
        'submitted_centre_id': centreId,
        'submitted_centre_name': centreName,
        'submitted_weight_kg': weight,
        'points_per_kg_at_submission': rate,
        'estimated_points': (weight * rate).round(),
        'evidence_path': null,
        'evidence_name': null,
        'status': 'PENDING',
        'verified_material_id': null,
        'verified_material_name': null,
        'verified_centre_id': null,
        'verified_centre_name': null,
        'verified_weight_kg': null,
        'points_per_kg_at_verification': null,
        'awarded_points': 0,
        'points_credited': false,
        'rejection_reason': null,
        'admin_notes': '',
        'verified_by': null,
        'verified_at': null,
        'is_deleted': false,
        'deleted_by': null,
        'deleted_at': null,
        'last_operation_id': null,
        'created_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      });
      // No record read: missing records have no owner to authorize the read.
      // Create-only rules reject an existing ID instead of overwriting it.
    });
  }

  /// All reads precede writes; Firestore retries on conflicting snapshots.
  @override
  Future<void> writeInitialVerification(String uid, String recordId, {
    String? materialId, double? weight, String? rejectionReason,
  }) async {
    _requireRoleOwner(uid);
    final approve = rejectionReason == null;
    if (!RegExp(r'^REC-[a-f0-9]{32}$').hasMatch(recordId) ||
        (approve && (materialId == null || materialId.trim().isEmpty ||
          materialId.contains('/') || materialId.length > 128 ||
          weight == null || !weight.isFinite || weight <= 0 || weight > 1000)) ||
        (rejectionReason != null && (materialId != null || weight != null ||
          rejectionReason.trim().isEmpty || rejectionReason.length > 500))) {
      throw ArgumentError('Invalid verification input.');
    }
    final role = _db.collection('admins').doc(uid);
    final record = _db.collection('records').doc(recordId);
    final notice = _db.collection('notifications').doc(recordId);
    final expectedStatus = approve ? 'APPROVED' : 'REJECTED';

    bool matchesDecision(Map<String, dynamic>? d, Map<String, dynamic>? n) {
      return d != null && n != null &&
          d['is_deleted'] == false && d['status'] == expectedStatus &&
          d['last_operation_id'] == recordId && d['verified_by'] == uid &&
          d['points_credited'] == approve &&
          n['record_id'] == recordId && n['operation_id'] == recordId &&
          n['recipient_uid'] == d['user_id'] && n['created_by'] == uid &&
          n['type'] == (approve ? 'approved' : 'rejected') &&
          n['title'] == (approve ? 'Submission approved' : 'Submission rejected') &&
          n['message'] == (approve ? 'Your recycling submission has been approved.' : rejectionReason) &&
          (approve
            ? d['verified_material_id'] == materialId && d['verified_weight_kg'] == weight
            : d['rejection_reason'] == rejectionReason && d['awarded_points'] == 0);
    }

    try {
      await _db.runTransaction<void>((transaction) async {
        _requireRoleOwner(uid);
        final admin = await transaction.get(role);
        if (!_validAdminRole(admin.data())) {
          throw StateError('Active admin role required.');
        }
        final d = (await transaction.get(record)).data();
        if (d == null || d['is_deleted'] != false) {
          throw StateError('Submission not found.');
        }
        final owner = d['user_id'];
        if (owner is! String || owner.isEmpty || owner.contains('/')) {
          throw StateError('Invalid record owner.');
        }
        final priorNotice = await transaction.get(notice);
        _requireRoleOwner(uid);
        // Idempotent exact repeat of the same completed decision.
        if (matchesDecision(d, priorNotice.data())) {
          return;
        }
        if (d['status'] != 'PENDING' || d['points_credited'] != false ||
            d['awarded_points'] != 0 ||
            (d['last_operation_id'] != null &&
              !RegExp(r'^ADJ-[a-f0-9]{32}$').hasMatch(d['last_operation_id'].toString())) ||
            priorNotice.exists) {
          throw StateError('Only an unverified pending submission may be decided.');
        }
        final update = <String, dynamic>{
          'status': expectedStatus,
          'verified_by': uid,
          'verified_at': FieldValue.serverTimestamp(),
          'updated_at': FieldValue.serverTimestamp(),
          'last_operation_id': recordId,
        };
        if (approve) {
          final path = d['evidence_path'];
          if (path is! String || path.trim().isEmpty) {
            throw StateError('Evidence must be attached before approval.');
          }
          final material = (await transaction.get(
            _db.collection('materials').doc(materialId!),
          )).data();
          final rate = material?['points_per_kg'];
          final name = material?['name'];
          if (material?['is_active'] != true || rate is! int || rate <= 0 ||
              rate > 10000 || name is! String || name.trim().isEmpty) {
            throw StateError('Invalid verified material.');
          }
          final wallet = _db.collection('users').doc(owner);
          final p = (await transaction.get(wallet)).data();
          final available = p?['available_points'];
          final earned = p?['earned_points'];
          final spent = p?['spent_points'];
          final award = (weight! * rate).round();
          if (available is! int || earned is! int || spent is! int ||
              available < 0 || earned < 0 || spent < 0 ||
              available != earned - spent || earned + award > 1000000000 ||
              p?['last_operation_id'] == recordId) {
            throw StateError('Invalid wallet counters.');
          }
          _requireRoleOwner(uid);
          update.addAll({
            'verified_material_id': materialId,
            'verified_material_name': name,
            'verified_weight_kg': weight,
            'points_per_kg_at_verification': rate,
            'awarded_points': award,
            'points_credited': true,
            'rejection_reason': null,
          });
          transaction.update(wallet, {
            'available_points': available + award,
            'earned_points': earned + award,
            'last_operation_id': recordId,
            'updated_at': FieldValue.serverTimestamp(),
          });
        } else {
          update.addAll({
            'verified_material_id': null,
            'verified_material_name': null,
            'verified_weight_kg': null,
            'points_per_kg_at_verification': null,
            'awarded_points': 0,
            'points_credited': false,
            'rejection_reason': rejectionReason,
          });
        }
        _requireRoleOwner(uid);
        transaction.update(record, update);
        transaction.set(notice, {
          'recipient_uid': owner,
          'title': approve ? 'Submission approved' : 'Submission rejected',
          'message': approve ? 'Your recycling submission has been approved.' : rejectionReason,
          'type': approve ? 'approved' : 'rejected',
          'record_id': recordId,
          'operation_id': recordId,
          'created_by': uid,
          'created_at': FieldValue.serverTimestamp(),
        });
      });
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied' && error.code != 'aborted') rethrow;
      // A competing commit can make the stale attempt fail rules instead of
      // automatically retrying. Never retry the credit blindly: read back
      // the exact same decision and immutable notice under a fresh role check.
      bool confirmed = false;
      try {
        _requireRoleOwner(uid);
        if (await readActiveAdminRole(uid)) {
          const options = GetOptions(source: Source.server);
          final r = await record.get(options);
          final n = await notice.get(options);
          _requireRoleOwner(uid);
          confirmed = !r.metadata.isFromCache && !r.metadata.hasPendingWrites &&
              !n.metadata.isFromCache && !n.metadata.hasPendingWrites &&
              matchesDecision(r.data(), n.data()) &&
              await readActiveAdminRole(uid);
          _requireRoleOwner(uid);
        }
      } catch (_) {
        confirmed = false;
      }
      if (!confirmed) rethrow;
      // The matching decision is already committed; no additional write.
    }
  }

  @override
  Future<void> writeRecordAdjustment(String uid, String recordId, String operationId, {
    required bool delete, String? status, String? materialId, String? centreId,
    double? weight, String? rejectionReason, String? adminNotes,
  }) async {
    _requireRoleOwner(uid);
    bool validId(String? id) => id != null && id.trim().isNotEmpty &&
        id.length <= 128 && !id.contains('/');
    if (!RegExp(r'^REC-[a-f0-9]{32}$').hasMatch(recordId) ||
        !RegExp(r'^ADJ-[a-f0-9]{32}$').hasMatch(operationId) ||
        (!delete && (!const ['PENDING','APPROVED','REJECTED'].contains(status) ||
          !validId(materialId) || !validId(centreId) || weight == null ||
          !weight.isFinite || weight <= 0 || weight > 1000 ||
          adminNotes == null || adminNotes.length > 1000 ||
          (status == 'REJECTED' && (rejectionReason == null ||
            rejectionReason.trim().isEmpty || rejectionReason.length > 500)) ||
          (status != 'REJECTED' && rejectionReason != null)))) {
      throw ArgumentError('Invalid adjustment input.');
    }
    final role = _db.collection('admins').doc(uid);
    final ref = _db.collection('records').doc(recordId);
    final notice = _db.collection('notifications').doc(operationId);
    await _db.runTransaction<void>((tx) async {
      _requireRoleOwner(uid);
      if (!_validAdminRole((await tx.get(role)).data())) {
        throw StateError('Active admin role required.');
      }
      final before = (await tx.get(ref)).data();
      final prior = await tx.get(notice);
      _requireRoleOwner(uid);
      if (before == null) throw StateError('Submission not found.');
      if (prior.exists) {
        final n = prior.data()!;
        if (n['record_id'] == recordId && n['operation_id'] == operationId &&
            n['created_by'] == uid && n['recipient_uid'] == before['user_id'] &&
            before['last_operation_id'] == operationId &&
            (delete ? before['is_deleted'] == true && n['type'] == 'deleted'
              : before['is_deleted'] == false && n['type'] == 'updated' &&
                before['status'] == status && before['verified_material_id'] == materialId &&
                before['verified_centre_id'] == centreId && before['verified_weight_kg'] == weight &&
                before['rejection_reason'] == rejectionReason && before['admin_notes'] == adminNotes)) {
          return;
        }
        throw StateError('Adjustment operation ID already used.');
      }
      if (before['is_deleted'] != false) throw StateError('Submission already deleted.');
      final owner = before['user_id'];
      final oldAward = before['awarded_points'];
      final oldStatus = before['status'];
      if (owner is! String || !validId(owner) || oldAward is! int ||
          oldAward < 0 || oldAward > 10000000 ||
          !const ['PENDING','APPROVED','REJECTED'].contains(oldStatus) ||
          before['points_credited'] != (oldStatus == 'APPROVED') ||
          (oldStatus != 'APPROVED' && oldAward != 0)) {
        throw StateError('Invalid original record.');
      }
      final oldCredit = before['points_credited'] == true ? oldAward : 0;
      var newCredit = 0;
      final update = <String,dynamic>{
        'last_operation_id': operationId,
        'updated_at': FieldValue.serverTimestamp(),
      };
      if (delete) {
        update.addAll({
          'is_deleted': true, 'points_credited': false,
          'deleted_by': uid, 'deleted_at': FieldValue.serverTimestamp(),
        });
      } else {
        final m = (await tx.get(_db.collection('materials').doc(materialId!))).data();
        final c = (await tx.get(_db.collection('recycling_centres').doc(centreId!))).data();
        final name = m?['name'];
        final centreName = c?['name'];
        final accepted = c?['accepted_material_ids'];
        if (m?['is_active'] != true || c?['is_active'] != true ||
            name is! String || name.trim().isEmpty ||
            centreName is! String || centreName.trim().isEmpty ||
            accepted is! List || !accepted.contains(materialId)) {
          throw StateError('Invalid active material/centre selection.');
        }
        int? rate;
        if (status == 'APPROVED') {
          final evidence = before['evidence_path'];
          if (evidence is! String || evidence.trim().isEmpty || evidence.length > 1000) {
            throw StateError('Evidence must be attached before approval.');
          }
          final chosen = oldStatus == 'APPROVED' &&
              before['verified_material_id'] == materialId
              ? before['points_per_kg_at_verification'] : m?['points_per_kg'];
          if (chosen is! int || chosen <= 0 || chosen > 10000) {
            throw StateError('Invalid verification rate.');
          }
          rate = chosen;
          newCredit = (weight! * rate).round();
        }
        update.addAll({
          'status': status, 'verified_material_id': materialId,
          'verified_material_name': name, 'verified_centre_id': centreId,
          'verified_centre_name': centreName, 'verified_weight_kg': weight,
          'points_per_kg_at_verification': rate,
          'awarded_points': newCredit, 'points_credited': status == 'APPROVED',
          'rejection_reason': rejectionReason, 'admin_notes': adminNotes,
          'verified_by': uid, 'verified_at': FieldValue.serverTimestamp(),
        });
      }
      final delta = newCredit - oldCredit;
      if (delta != 0) {
        final wallet = _db.collection('users').doc(owner);
        final p = (await tx.get(wallet)).data();
        final available = p?['available_points'];
        final earned = p?['earned_points'];
        final spent = p?['spent_points'];
        if (available is! int || earned is! int || spent is! int ||
            available < 0 || earned < 0 || spent < 0 ||
            available != earned - spent || earned > 1000000000 ||
            available + delta < 0 || earned + delta < 0 ||
            earned + delta > 1000000000 || p?['last_operation_id'] == operationId) {
          throw StateError('Wallet adjustment would violate balance integrity.');
        }
        _requireRoleOwner(uid);
        tx.update(wallet, {
          'available_points': available + delta, 'earned_points': earned + delta,
          'last_operation_id': operationId, 'updated_at': FieldValue.serverTimestamp(),
        });
      }
      _requireRoleOwner(uid);
      tx.update(ref, update);
      tx.set(notice, {
        'recipient_uid': owner,
        'title': delete ? 'Submission deleted' : 'Submission updated',
        'message': delete ? 'Your recycling submission has been removed.' :
            'Your recycling submission has been updated.',
        'type': delete ? 'deleted' : 'updated',
        'record_id': recordId, 'operation_id': operationId,
        'created_by': uid, 'created_at': FieldValue.serverTimestamp(),
        'previous_award': oldCredit, 'new_award': newCredit,
        'points_delta': delta, 'previous_status': oldStatus,
        'new_status': delete ? 'DELETED' : status,
      });
    });
  }

  /// The operation ID is supplied once per user-confirmed purchase and reused
  /// on retry. Codes are prototype identifiers, not merchant credentials.
  @override
  Future<void> writeRedemption(String uid, String operationId, {
    required String voucherId, required int expectedPointsCost,
  }) async {
    _requireRoleOwner(uid);
    if (!RegExp(r'^RDM-[a-f0-9]{32}$').hasMatch(operationId) ||
        voucherId.trim().isEmpty || voucherId.contains('/') ||
        voucherId.length > 128 || expectedPointsCost <= 0 ||
        expectedPointsCost > 1000000000) {
      throw ArgumentError('Invalid redemption input.');
    }
    final wallet = _db.collection('users').doc(uid);
    final voucher = _db.collection('vouchers').doc(voucherId);
    final redemption = _db.collection('redemptions').doc(operationId);

    // An absent document is not readable under owner-only rules. Do not
    // loosen those rules just to probe for absence. Create-only rules protect
    // the ID even if a different user's existing document cannot be read.
    Future<bool> alreadyCommitted() async {
      _requireRoleOwner(uid);
      try {
        final snap = await redemption.get(const GetOptions(source: Source.server));
        _requireRoleOwner(uid);
        if (snap.metadata.isFromCache || snap.metadata.hasPendingWrites) {
          throw StateError('Server-confirmed redemption required.');
        }
        final d = snap.data();
        if (d == null) return false;
        if (d['user_id'] == uid && d['voucher_id'] == voucherId &&
            d['operation_id'] == operationId && d['code'] == operationId &&
            d['points_spent'] == expectedPointsCost &&
            d['redeemed_at'] is Timestamp && d['expires_at'] is Timestamp) {
          return true;
        }
        throw StateError('Operation ID already used for another redemption.');
      } on FirebaseException catch (error) {
        if (error.code == 'permission-denied') return false;
        rethrow;
      }
    }

    if (await alreadyCommitted()) return;
    try {
      await _db.runTransaction<void>((tx) async {
        _requireRoleOwner(uid);
        final v = (await tx.get(voucher)).data();
        final p = (await tx.get(wallet)).data();
        _requireRoleOwner(uid);
        final cost = v?['points_cost'];
        final name = v?['name'];
        final merchant = v?['merchant'];
        if (v?['is_active'] != true || cost is! int || cost <= 0 ||
            cost > 1000000000 || name is! String || name.trim().isEmpty ||
            merchant is! String || merchant.trim().isEmpty) {
          throw StateError('Voucher is unavailable.');
        }
        if (cost != expectedPointsCost) {
          throw StateError('Voucher cost changed. Refresh and confirm again.');
        }
        final available = p?['available_points'];
        final earned = p?['earned_points'];
        final spent = p?['spent_points'];
        if (available is! int || earned is! int || spent is! int ||
            available < 0 || earned < 0 || spent < 0 ||
            earned > 1000000000 || available != earned - spent ||
            p?['last_operation_id'] == operationId) {
          throw StateError('Invalid wallet counters or completed operation.');
        }
        if (available < cost) throw StateError('Insufficient available points.');
        // The rules bind redeemed_at to server time and validate the
        // client-computed expiry within five minutes of server time + 30 days.
        final expiry = DateTime.now().toUtc().add(const Duration(days: 30));
        _requireRoleOwner(uid);
        tx.update(wallet, {
          'available_points': available - cost,
          'spent_points': spent + cost,
          'last_operation_id': operationId,
          'updated_at': FieldValue.serverTimestamp(),
        });
        tx.set(redemption, {
          'user_id': uid, 'voucher_id': voucherId, 'voucher_name': name,
          'merchant': merchant, 'points_spent': cost, 'code': operationId,
          'redeemed_at': FieldValue.serverTimestamp(),
          'expires_at': Timestamp.fromDate(expiry),
          'operation_id': operationId,
        });
      });
    } catch (_) {
      // A competing same-ID commit may cause either rules denial or a stale
      // insufficient-balance error. Never retry debit blindly.
      var confirmed = false;
      try { confirmed = await alreadyCommitted(); } catch (_) { /* Preserve original error. */ }
      _requireRoleOwner(uid);
      if (!confirmed) rethrow;
    }
  }
}
