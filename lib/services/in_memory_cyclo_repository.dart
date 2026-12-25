import 'dart:typed_data';

import '../models/admin_account.dart';
import '../models/app_notification.dart';
import '../models/collection_point.dart';
import '../models/material_item.dart';
import '../models/recycle_record.dart';
import '../models/user.dart';
import 'cyclo_repository.dart';

/// Demo implementation. Replace this class with SQLite/Firebase/MySQL while
/// keeping the CycloRepository contract stable for the User and Admin modules.
class InMemoryCycloRepository extends CycloRepository {
  final List<RecycleRecord> _records = [];
  final List<CollectionPoint> _centres = [];
  final List<MaterialItem> _materials = [];
  final List<AppNotification> _notifications = [];
  final List<CycloUser> _users = [];
  final List<AdminAccount> _admins;

  // Demo credentials for the coursework prototype: admin / admin123.
  static const AdminAccount demoAdmin = AdminAccount(
    username: 'admin',
    password: 'admin123',
    displayName: 'Cyclo Administrator',
  );

  InMemoryCycloRepository({bool includeDemoAccounts = true})
      : _admins = includeDemoAccounts ? [demoAdmin] : [] {
    if (includeDemoAccounts) _seedUsers();
    _seedCentres();
    _seedMaterials();
    if (includeDemoAccounts) _seedRecords();
  }

  @override
  List<RecycleRecord> get records => List.unmodifiable(_records);

  @override
  List<CollectionPoint> get centres => List.unmodifiable(_centres);

  @override
  List<MaterialItem> get materials => List.unmodifiable(_materials);

  @override
  List<AppNotification> get notifications => List.unmodifiable(_notifications);

  @override
  List<CycloUser> get users => List.unmodifiable(_users);

  @override
  List<AdminAccount> get admins => List.unmodifiable(_admins);

  @override
  Map<String, int> get materialRates => {
        for (final item in _materials.where((item) => item.isActive))
          item.name: item.pointsPerKg,
      };

  @override
  Future<List<RecycleRecord>> fetchRecords() async => records;

  @override
  Future<List<RecycleRecord>> fetchRecordsForUser(String userId) async =>
      recordsForUser(userId);

  @override
  Future<List<CollectionPoint>> fetchCentres() async => centres;

  @override
  Future<List<MaterialItem>> fetchMaterials() async => materials;

  @override
  Future<List<AppNotification>> fetchNotifications() async => notifications;

  @override
  Future<List<CycloUser>> fetchUsers() async => users;

  @override
  Future<List<AdminAccount>> fetchAdmins() async => admins;

  @override
  Future<RecycleRecord?> fetchRecordById(String id) async => recordById(id);

  @override
  Future<MaterialItem?> fetchMaterialByName(String name) async =>
      materialByName(name);

  @override
  List<RecycleRecord> recordsForUser(String userId) => _records
      .where((record) => record.userId == userId)
      .toList(growable: false);

  @override
  List<AppNotification> notificationsForUser(String userId) => _notifications
      .where((notification) =>
          notification.userId == userId || notification.userId == '*')
      .toList(growable: false);

  @override
  RecycleRecord? recordById(String id) {
    for (final record in _records) {
      if (record.id == id) return record;
    }
    return null;
  }

  @override
  MaterialItem? materialByName(String name) {
    for (final item in _materials) {
      if (item.name == name && item.isActive) return item;
    }
    return null;
  }

  @override
  AdminAccount? authenticateAdmin(String username, String password) {
    for (final admin in _admins) {
      if (admin.username.toLowerCase() == username.trim().toLowerCase() &&
          admin.password == password) {
        return admin;
      }
    }
    return null;
  }

  @override
  Future<void> createUser(CycloUser user) async {
    if (user.fullName.trim().isEmpty || user.username.trim().isEmpty ||
        user.email.trim().isEmpty || user.password.isEmpty) {
      throw ArgumentError('Name, username, email and password are required.');
    }
    if (_users.any((item) => item.username.toLowerCase() == user.username.toLowerCase())) {
      throw StateError('A user with this username already exists.');
    }
    if (_users.any((item) => item.email.toLowerCase() == user.email.toLowerCase())) {
      throw StateError('A user with this email already exists.');
    }
    _users.add(user);
    notifyListeners();
  }

  @override
  Future<void> updateUser(CycloUser user) async {
    final index = _users.indexWhere((item) => item.username == user.username);
    if (index < 0) throw StateError('User account no longer exists.');
    _users[index] = user;
    notifyListeners();
  }

  @override
  Future<void> deleteUser(String username) async {
    if (_records.any((record) => record.userId == username)) {
      throw StateError('This user has recycling records and cannot be deleted.');
    }
    final before = _users.length;
    _users.removeWhere((user) => user.username == username);
    if (_users.length == before) throw StateError('User account no longer exists.');
    notifyListeners();
  }

  @override
  Future<void> createAdmin(AdminAccount admin) async {
    if (admin.username.trim().isEmpty || admin.password.isEmpty ||
        admin.displayName.trim().isEmpty) {
      throw ArgumentError('Admin username, password and display name are required.');
    }
    if (_admins.any((item) => item.username.toLowerCase() == admin.username.toLowerCase())) {
      throw StateError('An admin with this username already exists.');
    }
    _admins.add(admin);
    notifyListeners();
  }

  @override
  Future<void> updateAdmin(AdminAccount admin) async {
    final index = _admins.indexWhere((item) => item.username == admin.username);
    if (index < 0) throw StateError('Admin account no longer exists.');
    _admins[index] = admin;
    notifyListeners();
  }

  @override
  Future<void> deleteAdmin(String username) async {
    if (_admins.length <= 1) throw StateError('At least one admin account must remain.');
    final before = _admins.length;
    _admins.removeWhere((admin) => admin.username == username);
    if (_admins.length == before) throw StateError('Admin account no longer exists.');
    notifyListeners();
  }

  String _newId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}';

  void _notifyUser({
    required String userId,
    required String title,
    required String message,
    required String type,
  }) {
    _notifications.insert(
      0,
      AppNotification(
        id: _newId('NTF'),
        userId: userId,
        title: title,
        message: message,
        type: type,
        createdAt: DateTime.now(),
      ),
    );
  }

  void _seedUsers() {
    // These are sample identities for seeded admin records, not login accounts.
    _users.addAll(const [
      CycloUser(
        fullName: 'Aina Rahman',
        username: 'demo-aina',
        email: 'aina.demo@cyclo.local',
        password: 'seed-only-not-a-login-password',
      ),
      CycloUser(
        fullName: 'Hafiz Zainal',
        username: 'demo-hafiz',
        email: 'hafiz.demo@cyclo.local',
        password: 'seed-only-not-a-login-password',
      ),
      CycloUser(
        fullName: 'Sara Ismail',
        username: 'demo-sara',
        email: 'sara.demo@cyclo.local',
        password: 'seed-only-not-a-login-password',
      ),
      CycloUser(
        fullName: 'Amir Hakim',
        username: 'demo-amir',
        email: 'amir.demo@cyclo.local',
        password: 'seed-only-not-a-login-password',
      ),
    ]);
  }

  void _seedCentres() {
    _centres.addAll(const [
      CollectionPoint(
        id: 'CTR-001',
        name: 'Tzu Chi Recycling Centre - Sungai Chua',
        address: '332, Kampung Baru Sungai Chua, Jalan 10, 43000 Kajang, Selangor',
        hours: 'Please contact the centre or check its latest listing.',
        note: 'Community recycling point. Confirm accepted materials before visiting.',
        acceptedMaterials: ['Plastic', 'Paper', 'Glass', 'Metal'],
      ),
      CollectionPoint(
        id: 'CTR-002',
        name: 'Asajaya Recycling Centre - Kajang',
        address: '2, Jalan Asa 11, Taman Asa Jaya, 43000 Kajang, Selangor',
        hours: 'Listed hours: Tuesday 9am–11am, Thursday 9am–12pm, Friday 7pm–8:30pm.',
        note: 'Community recycling point. Confirm accepted materials and hours before visiting.',
        acceptedMaterials: ['Plastic', 'Paper', 'Glass', 'Metal'],
      ),
    ]);
  }

  void _seedMaterials() {
    _materials.addAll(const [
      MaterialItem(id: 'MAT-001', name: 'Plastic', pointsPerKg: 10),
      MaterialItem(id: 'MAT-002', name: 'Paper', pointsPerKg: 5),
      MaterialItem(id: 'MAT-003', name: 'Glass', pointsPerKg: 8),
      MaterialItem(id: 'MAT-004', name: 'Metal', pointsPerKg: 15),
    ]);
  }

  void _seedRecords() {
    final now = DateTime.now();
    _records.addAll([
      RecycleRecord(
        id: 'REC-2026-001',
        userId: 'demo-aina',
        userName: 'Aina Rahman',
        material: 'Glass',
        weight: 90.0,
        points: 720,
        date: now.subtract(const Duration(hours: 2)),
        collectionPoint: 'Tzu Chi Recycling Centre - Sungai Chua',
        evidence: Uint8List(0),
        evidenceName: 'Placeholder evidence',
        status: 'Pending',
      ),
      RecycleRecord(
        id: 'REC-2026-002',
        userId: 'demo-hafiz',
        userName: 'Hafiz Zainal',
        material: 'Plastic',
        weight: 12.5,
        points: 125,
        date: now.subtract(const Duration(hours: 5)),
        collectionPoint: 'Asajaya Recycling Centre - Kajang',
        evidence: Uint8List(0),
        evidenceName: 'Placeholder evidence',
        status: 'Pending',
      ),
      RecycleRecord(
        id: 'REC-2026-003',
        userId: 'demo-sara',
        userName: 'Sara Ismail',
        material: 'Metal',
        weight: 6.0,
        points: 90,
        date: now.subtract(const Duration(days: 1)),
        collectionPoint: 'Tzu Chi Recycling Centre - Sungai Chua',
        evidence: Uint8List(0),
        evidenceName: 'Placeholder evidence',
        status: 'Approved',
        verifiedWeight: 6.0,
        awardedPoints: 90,
        verifiedBy: 'Cyclo Administrator',
        verifiedAt: now.subtract(const Duration(hours: 20)),
        pointsCredited: true,
      ),
      RecycleRecord(
        id: 'REC-2026-004',
        userId: 'demo-amir',
        userName: 'Amir Hakim',
        material: 'Paper',
        weight: 4.0,
        points: 20,
        date: now.subtract(const Duration(days: 2)),
        collectionPoint: 'Asajaya Recycling Centre - Kajang',
        evidence: Uint8List(0),
        evidenceName: 'Placeholder evidence',
        status: 'Rejected',
        rejectionReason: 'Scale reading not visible',
        pointsCredited: false,
      ),
    ]);
  }

  @override
  Future<void> createSubmission({
    required String userId,
    required String userName,
    required String material,
    required double weight,
    required int estimatedPoints,
    required String collectionPoint,
    required List<int> evidence,
    String? evidenceName,
  }) async {
    if (userId.trim().isEmpty || userName.trim().isEmpty ||
        !_users.any((user) => user.username == userId)) {
      throw StateError('A registered user account is required to submit recycling.');
    }
    if (weight <= 0 || !weight.isFinite || weight > 1000) {
      throw ArgumentError('Submitted weight must be between 0 and 1000 kg.');
    }
    if (evidence.isEmpty) {
      throw ArgumentError('A photo evidence file is required.');
    }
    if (evidence.length > 10 * 1024 * 1024) {
      throw ArgumentError('Photo evidence must be 10 MB or smaller.');
    }
    final selectedMaterial = materialByName(material);
    if (selectedMaterial == null) throw StateError('Select an active material.');
    CollectionPoint? centre;
    for (final item in _centres) {
      if (item.name == collectionPoint) {
        centre = item;
        break;
      }
    }
    if (centre == null) throw StateError('Select an available collection centre.');
    if (centre.acceptedMaterials.isNotEmpty &&
        !centre.acceptedMaterials.contains(material)) {
      throw StateError('This centre does not accept $material.');
    }
    // The repository recalculates the estimate from its current rate rather
    // than trusting a client-supplied number if the UI rate has gone stale.
    final calculatedPoints = (weight * selectedMaterial.pointsPerKg).round();
    final savedEstimate = estimatedPoints == calculatedPoints
        ? estimatedPoints
        : calculatedPoints;
    _records.insert(
      0,
      RecycleRecord(
        id: _newId('REC'),
        userId: userId,
        userName: userName,
        material: material,
        weight: weight,
        points: savedEstimate,
        date: DateTime.now(),
        collectionPoint: collectionPoint,
        evidence: Uint8List.fromList(evidence),
        evidenceName: evidenceName,
        status: 'Pending',
      ),
    );
    notifyListeners();
  }

  @override
  Future<void> approveSubmission({
    required String recordId,
    required String verifiedBy,
    required double verifiedWeight,
    required String verifiedMaterial,
  }) async {
    final record = recordById(recordId);
    if (record == null) throw StateError('Submission no longer exists.');
    if (!record.isPending || record.pointsCredited || record.isApproved) {
      throw StateError('Only a pending submission can be approved.');
    }
    if (!verifiedWeight.isFinite || verifiedWeight <= 0 || verifiedWeight > 1000) {
      throw ArgumentError('Verified weight must be between 0 and 1000 kg.');
    }
    final material = materialByName(verifiedMaterial);
    if (material == null) throw StateError('Select an active material.');
    CollectionPoint? centre;
    for (final item in _centres) {
      if (item.name == record.collectionPoint) {
        centre = item;
        break;
      }
    }
    if (centre == null) throw StateError('The linked collection centre no longer exists.');
    if (centre.acceptedMaterials.isNotEmpty &&
        !centre.acceptedMaterials.contains(verifiedMaterial)) {
      throw StateError('The linked centre does not accept $verifiedMaterial.');
    }

    // Atomic boundary for the database implementation: update the record and
    // credit its points in one transaction, guarded by points_credited = false.
    record.verifiedWeight = verifiedWeight;
    record.verifiedMaterial = verifiedMaterial;
    record.awardedPoints = (verifiedWeight * material.pointsPerKg).round();
    record.status = 'Approved';
    record.pointsCredited = true;
    record.rejectionReason = null;
    record.verifiedBy = verifiedBy;
    record.verifiedAt = DateTime.now();
    _notifyUser(
      userId: record.userId,
      title: 'Recycling submission approved',
      message:
          '${record.awardedPoints} points have been credited for ${record.effectiveMaterial} (${record.effectiveWeight.toStringAsFixed(1)} kg).',
      type: 'approved',
    );
    notifyListeners();
  }

  @override
  Future<void> rejectSubmission({
    required String recordId,
    required String verifiedBy,
    required String reason,
  }) async {
    final record = recordById(recordId);
    if (record == null) throw StateError('Submission no longer exists.');
    if (!record.isPending || record.pointsCredited || record.isApproved) {
      throw StateError('Only a pending submission can be rejected.');
    }
    if (reason.trim().isEmpty) throw ArgumentError('A rejection reason is required.');
    record.status = 'Rejected';
    record.rejectionReason = reason.trim();
    record.awardedPoints = 0;
    record.pointsCredited = false;
    record.verifiedBy = verifiedBy;
    record.verifiedAt = DateTime.now();
    _notifyUser(
      userId: record.userId,
      title: 'Recycling submission rejected',
      message: 'Reason: ${record.rejectionReason}',
      type: 'rejected',
    );
    notifyListeners();
  }

  @override
  Future<void> updateSubmission({
    required String recordId,
    required String verifiedBy,
    required String material,
    required double verifiedWeight,
    required String collectionPoint,
    required String status,
    required String rejectionReason,
    required String adminNotes,
  }) async {
    final record = recordById(recordId);
    if (record == null) throw StateError('Submission no longer exists.');
    if (!verifiedWeight.isFinite || verifiedWeight <= 0 || verifiedWeight > 1000) {
      throw ArgumentError('Weight must be between 0 and 1000 kg.');
    }
    final selectedMaterial = materialByName(material);
    if (selectedMaterial == null) throw StateError('Select an active material.');
    CollectionPoint? centre;
    for (final item in _centres) {
      if (item.name == collectionPoint) {
        centre = item;
        break;
      }
    }
    if (centre == null) throw StateError('Select an available collection centre.');
    if (centre.acceptedMaterials.isNotEmpty &&
        !centre.acceptedMaterials.contains(material)) {
      throw StateError('This centre does not accept $material.');
    }
    final oldStatus = record.status;
    final normalisedStatus = status.toLowerCase();
    if (!['pending', 'approved', 'rejected'].contains(normalisedStatus)) {
      throw ArgumentError('Choose a valid submission status.');
    }
    if (normalisedStatus == 'rejected' && rejectionReason.trim().isEmpty) {
      throw ArgumentError('A rejection reason is required.');
    }

    record.verifiedWeight = verifiedWeight;
    record.verifiedMaterial = material;
    record.collectionPoint = collectionPoint;
    record.adminNotes = adminNotes.trim();
    record.status = normalisedStatus[0].toUpperCase() + normalisedStatus.substring(1);
    record.verifiedBy = normalisedStatus == 'pending' ? null : verifiedBy;
    record.verifiedAt = normalisedStatus == 'pending' ? null : DateTime.now();
    if (normalisedStatus == 'approved') {
      // The user's available balance is derived from approved, credited records.
      // Updating awardedPoints here adjusts only this record's contribution.
      record.awardedPoints = (verifiedWeight * selectedMaterial.pointsPerKg).round();
      record.pointsCredited = true;
      record.rejectionReason = null;
    } else {
      // Reversing approval removes this record from the credited-points total.
      record.awardedPoints = 0;
      record.pointsCredited = false;
      record.rejectionReason = normalisedStatus == 'rejected'
          ? rejectionReason.trim()
          : null;
    }

    _notifyUser(
      userId: record.userId,
      title: 'Recycling submission updated',
      message: 'Your record is now ${record.status.toUpperCase()}.'
          '${record.isRejected ? ' Reason: ${record.rejectionReason}' : ''}'
          '${record.isApproved ? ' ${record.awardedPoints} points credited.' : ''}',
      type: 'updated',
    );
    if (oldStatus != record.status) {
      _notifyUser(
        userId: record.userId,
        title: 'Submission status changed',
        message: 'Your submission status changed from $oldStatus to ${record.status}.',
        type: 'status',
      );
    }
    notifyListeners();
  }

  @override
  Future<void> deleteSubmission(String recordId, {required String deletedBy}) async {
    final index = _records.indexWhere((record) => record.id == recordId);
    if (index < 0) throw StateError('Submission no longer exists.');
    final record = _records[index];
    // Removing the record also removes its creditedPoints contribution from
    // the derived user total, so no separate balance can become out of sync.
    _records.removeAt(index);
    _notifyUser(
      userId: record.userId,
      title: 'Recycling submission removed',
      message: 'Submission ${record.id} was removed by $deletedBy.',
      type: 'deleted',
    );
    notifyListeners();
  }

  void _validateCentre(CollectionPoint centre) {
    if (centre.name.trim().isEmpty || centre.address.trim().isEmpty) {
      throw ArgumentError('Centre name and address are required.');
    }
    if (centre.acceptedMaterials.isEmpty) {
      throw ArgumentError('Select at least one accepted material.');
    }
    final lat = centre.latitude;
    final lng = centre.longitude;
    if ((lat == null) != (lng == null) ||
        (lat != null && (!lat.isFinite || lat < -90 || lat > 90)) ||
        (lng != null && (!lng.isFinite || lng < -180 || lng > 180))) {
      throw ArgumentError('Enter valid latitude and longitude coordinates.');
    }
  }

  @override
  Future<void> createCentre(CollectionPoint centre) async {
    _validateCentre(centre);
    if (_centres.any((item) => item.name.toLowerCase() == centre.name.toLowerCase())) {
      throw StateError('A centre with this name already exists.');
    }
    _centres.add(centre.copyWith(id: centre.id.isEmpty ? _newId('CTR') : centre.id));
    notifyListeners();
  }

  @override
  Future<void> updateCentre(CollectionPoint centre) async {
    _validateCentre(centre);
    final index = _centres.indexWhere((item) => item.id == centre.id);
    if (index < 0) throw StateError('Recycling centre no longer exists.');
    if (_centres.any((item) => item.id != centre.id &&
        item.name.toLowerCase() == centre.name.toLowerCase())) {
      throw StateError('A centre with this name already exists.');
    }
    final oldName = _centres[index].name;
    _centres[index] = centre;
    if (oldName != centre.name) {
      for (final record in _records) {
        if (record.collectionPoint == oldName) record.collectionPoint = centre.name;
      }
    }
    notifyListeners();
  }

  @override
  Future<void> deleteCentre(String centreId) async {
    CollectionPoint? centre;
    for (final item in _centres) {
      if (item.id == centreId) { centre = item; break; }
    }
    if (centre == null) throw StateError('Recycling centre no longer exists.');
    final selectedCentre = centre;
    if (_records.any((record) => record.collectionPoint == selectedCentre.name)) {
      throw StateError('This centre is used by existing records and cannot be deleted.');
    }
    _centres.removeWhere((item) => item.id == centreId);
    notifyListeners();
  }

  @override
  Future<void> createMaterial(MaterialItem material) async {
    if (material.name.trim().isEmpty) throw ArgumentError('Material name is required.');
    if (_materials.any((item) => item.name.toLowerCase() == material.name.toLowerCase())) {
      throw StateError('This material already exists.');
    }
    if (material.pointsPerKg <= 0) throw ArgumentError('Points per kg must be greater than zero.');
    _materials.add(material);
    _notifyUser(
      userId: '*',
      title: 'Recycling points rates updated',
      message: '${material.name} now earns ${material.pointsPerKg} points per kg.',
      type: 'material_rate',
    );
    notifyListeners();
  }

  @override
  Future<void> updateMaterial(MaterialItem material) async {
    if (material.name.trim().isEmpty) throw ArgumentError('Material name is required.');
    final index = _materials.indexWhere((item) => item.id == material.id);
    if (index < 0) throw StateError('Material no longer exists.');
    if (material.pointsPerKg <= 0) throw ArgumentError('Points per kg must be greater than zero.');
    if (_materials.any((item) => item.id != material.id &&
        item.name.toLowerCase() == material.name.toLowerCase())) {
      throw StateError('This material already exists.');
    }
    final oldName = _materials[index].name;
    _materials[index] = material;
    if (oldName != material.name) {
      for (var i = 0; i < _centres.length; i++) {
        final centre = _centres[i];
        if (centre.acceptedMaterials.contains(oldName)) {
          _centres[i] = centre.copyWith(
            acceptedMaterials: centre.acceptedMaterials
                .map((name) => name == oldName ? material.name : name)
                .toList(),
          );
        }
      }
    }
    _notifyUser(
      userId: '*',
      title: 'Recycling points rates updated',
      message: '${material.name} now earns ${material.pointsPerKg} points per kg.',
      type: 'material_rate',
    );
    notifyListeners();
  }

  @override
  Future<void> deleteMaterial(String materialId) async {
    MaterialItem? material;
    for (final item in _materials) {
      if (item.id == materialId) { material = item; break; }
    }
    if (material == null) throw StateError('Material no longer exists.');
    final selectedMaterial = material;
    if (_records.any((record) => record.material == selectedMaterial.name ||
        record.effectiveMaterial == selectedMaterial.name)) {
      throw StateError('This material is referenced by existing records.');
    }
    if (_centres.any((centre) => centre.acceptedMaterials.length == 1 &&
        centre.acceptedMaterials.single == selectedMaterial.name)) {
      throw StateError('A centre must accept at least one material.');
    }
    for (var i = 0; i < _centres.length; i++) {
      final centre = _centres[i];
      if (centre.acceptedMaterials.contains(selectedMaterial.name)) {
        _centres[i] = centre.copyWith(
          acceptedMaterials: centre.acceptedMaterials
              .where((name) => name != selectedMaterial.name)
              .toList(),
        );
      }
    }
    _materials.removeWhere((item) => item.id == materialId);
    notifyListeners();
  }

  @override
  Future<void> sendAnnouncement({required String title, required String message}) async {
    if (title.trim().isEmpty || message.trim().isEmpty) {
      throw ArgumentError('Announcement title and message are required.');
    }
    _notifyUser(
      userId: '*',
      title: title.trim(),
      message: message.trim(),
      type: 'announcement',
    );
    notifyListeners();
  }

  @override
  Future<void> markNotificationRead(String notificationId) async {
    AppNotification? notification;
    for (final item in _notifications) {
      if (item.id == notificationId) { notification = item; break; }
    }
    if (notification == null) return;
    notification.isRead = true;
    notifyListeners();
  }

  @override
  Future<void> deleteNotification(String notificationId) async {
    final before = _notifications.length;
    _notifications.removeWhere((item) => item.id == notificationId);
    if (_notifications.length == before) {
      throw StateError('Notification no longer exists.');
    }
    notifyListeners();
  }
}

