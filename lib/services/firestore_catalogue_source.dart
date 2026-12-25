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

class FirebaseCatalogueSource
    implements FirestoreCatalogueSource, FirestoreUserSource, FirestoreRecordSource {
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
}
