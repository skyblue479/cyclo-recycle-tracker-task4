import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Persistent identity, deliberately independent of the legacy password model.
class CycloIdentity {
  final String uid;
  final String fullName;
  final String username;
  final String email;

  const CycloIdentity({
    required this.uid,
    required this.fullName,
    required this.username,
    required this.email,
  });
}

class FirebaseIdentityService {
  FirebaseIdentityService({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _auth = auth ?? FirebaseAuth.instance,
      _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  Stream<User?> get authChanges => _auth.authStateChanges();
  User? get currentUser => _auth.currentUser;
  Future<void> signOut() => _auth.signOut();

  static String normalizeUsername(String input) => input.trim().toLowerCase();

  static void validateProfile(String name, String username) {
    if (name.trim().isEmpty || name.trim().length > 100) {
      throw ArgumentError('Enter a full name (1–100 characters).');
    }
    if (!RegExp(r'^[a-z0-9_][a-z0-9_-]{2,29}$')
        .hasMatch(normalizeUsername(username))) {
      throw ArgumentError('Username must be 3–30 letters, digits, underscores or hyphens; no leading hyphen.');
    }
  }

  Future<void> registerCredentials(String email, String password) async {
    await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  Future<void> signIn(String email, String password) async {
    await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  Future<CycloIdentity?> loadProfile() async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Sign in first.');
    final snapshot = await _db.collection('users').doc(user.uid).get(
      const GetOptions(source: Source.server),
    );
    final data = snapshot.data();
    if (data == null) return null;
    if (_auth.currentUser?.uid != user.uid) {
      throw StateError('Authentication session changed.');
    }
    return CycloIdentity(
      uid: user.uid,
      fullName: data['full_name'] as String,
      username: data['username'] as String,
      email: data['email'] as String,
    );
  }

  /// Can be retried after Auth signup succeeds but Firestore registration fails.
  /// Never overwrite an existing profile or username reservation.
  Future<CycloIdentity> completeProfile({
    required String fullName,
    required String username,
  }) async {
    validateProfile(fullName, username);
    final user = _auth.currentUser;
    final email = user?.email;
    if (user == null || email == null) throw StateError('Sign in first.');
    final existing = await loadProfile();
    if (existing != null) return existing;
    if (_auth.currentUser?.uid != user.uid) throw StateError('Session changed.');
    final normalized = normalizeUsername(username);
    final profile = _db.collection('users').doc(user.uid);
    final reservation = _db.collection('usernames').doc(normalized);
    final batch = _db.batch();
    batch.set(profile, {
      'full_name': fullName.trim(),
      'username': normalized,
      'username_normalized': normalized,
      'email': email,
      'available_points': 0,
      'earned_points': 0,
      'spent_points': 0,
      'last_operation_id': null,
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    });
    batch.set(reservation, {
      'user_id': user.uid,
      'created_at': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    final saved = await loadProfile();
    if (saved == null || saved.uid != user.uid) {
      throw StateError('Unable to verify saved profile.');
    }
    return saved;
  }

  /// Observe server-confirmed role changes for the current admin.
  /// Cached or uncommitted snapshots cannot establish or change privileges.
  Stream<String?> watchActiveAdminDisplayName(String uid) {
    return _db.collection('admins').doc(uid)
        .snapshots(includeMetadataChanges: true)
        .where((snapshot) => !snapshot.metadata.isFromCache &&
            !snapshot.metadata.hasPendingWrites)
        .map((snapshot) {
          final data = snapshot.data();
          final name = data?['display_name'];
          if (_auth.currentUser?.uid != uid ||
              data?['is_active'] != true || name is! String ||
              name.trim().isEmpty) {
            return null;
          }
          return name;
        });
  }

  /// Role lookup for an authenticated account, not a client-granted role.
  Future<String?> activeAdminDisplayName() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return null;
    final snapshot = await _db.collection('admins').doc(uid).get(
      const GetOptions(source: Source.server),
    );
    if (_auth.currentUser?.uid != uid) throw StateError('Session changed.');
    final data = snapshot.data();
    final name = data?['display_name'];
    if (data?['is_active'] != true || name is! String || name.trim().isEmpty) {
      return null;
    }
    return name;
  }
}
