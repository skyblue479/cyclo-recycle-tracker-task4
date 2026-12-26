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

class FirebaseCatalogueSource implements FirestoreCatalogueSource,
    FirestoreUserSource, FirestoreRecordSource, FirestoreNotificationSource,
    FirestoreRedemptionSource, FirestoreAdminRoleSource,
    FirestoreAdminDirectorySource, FirestoreAdminNotificationSource,
    FirestoreNotificationStateWriter, FirestoreCatalogueWriter,
    FirestoreAnnouncementWriter {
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
}
