import '../models/admin_account.dart';
import '../models/persistent_user_profile.dart';
import '../models/persistent_recycle_record.dart';
import 'firestore_catalogue_source.dart';
import 'firestore_user_mapper.dart';
import 'firestore_record_mapper.dart';

class PersistentAdminProfile {
  final String uid;
  final String username;
  final String displayName;
  final bool isActive;

  const PersistentAdminProfile({
    required this.uid, required this.username, required this.displayName,
    required this.isActive,
  });

  AdminAccount get legacyAdmin => AdminAccount(
    username: username, password: '', displayName: displayName,
  );
}

class AdminDirectory {
  final List<PersistentUserProfile> users;
  final List<PersistentAdminProfile> admins;
  final List<PersistentRecycleRecord> records;

  AdminDirectory({
    required List<PersistentUserProfile> users,
    required List<PersistentAdminProfile> admins,
    required List<PersistentRecycleRecord> records,
  }) : users = List.unmodifiable(users),
       admins = List.unmodifiable(admins),
       records = List.unmodifiable(records);
}

class FirestoreAdminDirectoryMapper {
  const FirestoreAdminDirectoryMapper._();

  static PersistentAdminProfile admin(String uid, Map<String, dynamic> data) {
    final username = data['username'];
    final name = data['display_name'];
    final active = data['is_active'];
    if (uid.trim().isEmpty || uid.contains('/') ||
        username is! String || username.trim().isEmpty ||
        name is! String || name.trim().isEmpty || active is! bool) {
      throw const FormatException('Invalid admin profile.');
    }
    return PersistentAdminProfile(
      uid: uid, username: username, displayName: name, isActive: active,
    );
  }

  static AdminDirectory map(AdminDirectoryDocuments docs, {required String adminUid}) {
    for (final list in [docs.users, docs.admins, docs.records]) {
      if (list.map((doc) => doc.id).toSet().length != list.length) {
        throw const FormatException('Duplicate directory document ID.');
      }
    }
    final users = docs.users.map((doc) => FirestoreUserMapper.profile(doc.id, doc.data))
        .toList()..sort((a,b) => a.uid.compareTo(b.uid));
    final admins = docs.admins.map((doc) => admin(doc.id, doc.data))
        .toList()..sort((a,b) => a.uid.compareTo(b.uid));
    if (!admins.any((item) => item.uid == adminUid && item.isActive)) {
      throw StateError('Current active admin absent from directory.');
    }
    final records = docs.records.map((doc) {
      final uid = doc.data['user_id'];
      if (uid is! String || uid.trim().isEmpty || uid.contains('/')) {
        throw const FormatException('Invalid submission owner.');
      }
      return FirestoreRecordMapper.record(doc.id, doc.data, ownerUid: uid);
    }).toList()..sort((a,b) {
      final order = b.createdAt.compareTo(a.createdAt);
      return order == 0 ? a.id.compareTo(b.id) : order;
    });
    return AdminDirectory(users: users, admins: admins, records: records);
  }
}
