import 'package:flutter/foundation.dart';

import '../models/admin_account.dart';
import '../models/app_notification.dart';
import '../models/collection_point.dart';
import '../models/material_item.dart';
import '../models/recycle_record.dart';
import '../models/user.dart';

abstract class CycloRepository extends ChangeNotifier {
  List<RecycleRecord> get records;
  List<CollectionPoint> get centres;
  List<MaterialItem> get materials;
  List<AppNotification> get notifications;
  List<CycloUser> get users;
  List<AdminAccount> get admins;

  // Async read methods keep the contract suitable for a future database
  // adapter. The synchronous getters above expose the current reactive cache.
  Future<List<RecycleRecord>> fetchRecords();
  Future<List<RecycleRecord>> fetchRecordsForUser(String userId);
  Future<List<CollectionPoint>> fetchCentres();
  Future<List<MaterialItem>> fetchMaterials();
  Future<List<AppNotification>> fetchNotifications();
  Future<List<CycloUser>> fetchUsers();
  Future<List<AdminAccount>> fetchAdmins();
  Future<RecycleRecord?> fetchRecordById(String id);
  Future<MaterialItem?> fetchMaterialByName(String name);

  List<RecycleRecord> recordsForUser(String userId);
  List<AppNotification> notificationsForUser(String userId);
  RecycleRecord? recordById(String id);
  MaterialItem? materialByName(String name);
  Map<String, int> get materialRates;
  AdminAccount? authenticateAdmin(String username, String password);
  Future<void> createUser(CycloUser user);
  Future<void> updateUser(CycloUser user);
  Future<void> deleteUser(String username);
  Future<void> createAdmin(AdminAccount admin);
  Future<void> updateAdmin(AdminAccount admin);
  Future<void> deleteAdmin(String username);

  Future<void> createSubmission({
    required String userId,
    required String userName,
    required String material,
    required double weight,
    required int estimatedPoints,
    required String collectionPoint,
    required List<int> evidence,
    String? evidenceName,
  });

  Future<void> approveSubmission({
    required String recordId,
    required String verifiedBy,
    required double verifiedWeight,
    required String verifiedMaterial,
  });

  Future<void> rejectSubmission({
    required String recordId,
    required String verifiedBy,
    required String reason,
  });

  Future<void> updateSubmission({
    required String recordId,
    required String verifiedBy,
    required String material,
    required double verifiedWeight,
    required String collectionPoint,
    required String status,
    required String rejectionReason,
    required String adminNotes,
  });

  Future<void> deleteSubmission(String recordId, {required String deletedBy});
  Future<void> createCentre(CollectionPoint centre);
  Future<void> updateCentre(CollectionPoint centre);
  Future<void> deleteCentre(String centreId);
  Future<void> createMaterial(MaterialItem material);
  Future<void> updateMaterial(MaterialItem material);
  Future<void> deleteMaterial(String materialId);
  Future<void> sendAnnouncement({required String title, required String message});
  Future<void> markNotificationRead(String notificationId);
  Future<void> deleteNotification(String notificationId);
}
