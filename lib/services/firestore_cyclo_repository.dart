import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/admin_account.dart';
import '../models/admin_dashboard_metrics.dart';
import '../models/app_notification.dart';
import '../models/collection_point.dart';
import '../models/material_item.dart';
import '../models/persistent_user_profile.dart';
import '../models/persistent_recycle_record.dart';
import '../models/persistent_redemption.dart';
import '../models/recycle_record.dart';
import '../models/user.dart';
import '../models/voucher_item.dart';
import 'cyclo_repository.dart';
import 'firestore_catalogue_mapper.dart';
import 'firestore_catalogue_source.dart';
import 'firestore_user_mapper.dart';
import 'firestore_record_mapper.dart';
import 'firestore_notification_mapper.dart';
import 'firestore_redemption_mapper.dart';
import 'firestore_admin_directory_mapper.dart';

/// One repository per authenticated session, with explicit user/admin scope.
/// No inheritance from the demo repository; no local mutation fallback.
class FirestoreCycloRepository extends CycloRepository {
  FirestoreCycloRepository({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    bool adminScope = false,
  }) : this.withSource(
    FirebaseCatalogueSource(auth: auth, firestore: firestore),
    adminScope: adminScope,
  );

  FirestoreCycloRepository.withSource(this._source, {this.adminScope = false}) {
    final uid = _source.currentUid;
    if (uid == null || uid.isEmpty) {
      throw StateError('An authenticated session is required.');
    }
    if (adminScope && _source is! FirestoreAdminRoleSource) {
      throw UnsupportedError('Admin scope requires a role data source.');
    }
    sessionUid = uid;
    _subscription = _source.uidChanges.listen(
      (uid) {
        if (uid != sessionUid) _invalidate();
      },
      onError: (Object error) => _invalidate(),
      onDone: _invalidate,
    );
    if (adminScope) {
      _roleSubscription = (_source as FirestoreAdminRoleSource)
          .watchActiveAdminRole(uid).listen(
        (active) { if (!active) _invalidate(); },
        onError: (Object error) => _invalidate(),
        onDone: _invalidate,
      );
    }
  }

  final FirestoreCatalogueSource _source;
  final bool adminScope;
  StreamSubscription<bool>? _roleSubscription;
  bool _adminAuthorized = false;
  Future<void>? _adminRolePending;

  bool get isAdminAuthorized => sessionActive && adminScope && _adminAuthorized;

  /// Verify again before privileged operations. A role stream can revoke an
  /// established session, but cannot grant access by itself.
  Future<void> verifyAdminSession() {
    _requireSession();
    if (!adminScope) throw StateError('Admin scope is required.');
    return _adminRolePending ??= Future<void>.microtask(_verifyAdminRole)
        .whenComplete(() { _adminRolePending = null; });
  }

  Future<void> _verifyAdminRole() async {
    _requireSession();
    try {
      final active = await (_source as FirestoreAdminRoleSource)
          .readActiveAdminRole(sessionUid);
      _requireSession();
      if (!active) throw StateError('Active admin role required.');
      if (!_adminAuthorized) {
        _adminAuthorized = true;
        notifyListeners();
      }
      _requireSession();
    } catch (_) {
      _invalidate();
      rethrow;
    }
  }

  void _requireUserScope() {
    _requireSession();
    if (adminScope) throw StateError('Own-user operations require user scope.');
  }

  AdminDirectory? _directory;
  Future<void>? _directoryPending;
  bool _directoryLoading = false;
  Object? _directoryError;

  AdminDirectory? get adminDirectory => isAdminAuthorized ? _directory : null;
  bool get isAdminDirectoryLoaded => adminDirectory != null;
  bool get isAdminDirectoryLoading => sessionActive && adminScope && _directoryLoading;
  Object? get adminDirectoryError => sessionActive && adminScope ? _directoryError : null;

  void _clearDirectory() {
    _directory = null;
  }

  Future<void> refreshAdminDirectory() {
    _requireSession();
    if (!adminScope) throw StateError('Admin scope is required.');
    if (_source is! FirestoreAdminDirectorySource) {
      throw UnsupportedError('Admin directory requires an admin data source.');
    }
    return _directoryPending ??= Future<void>.microtask(_loadAdminDirectory)
        .whenComplete(() { _directoryPending = null; });
  }

  Future<void> _loadAdminDirectory() async {
    _requireSession();
    _clearDirectory();
    _directoryLoading = true;
    _directoryError = null;
    notifyListeners();
    try {
      await verifyAdminSession();
      _requireSession();
      final docs = await (_source as FirestoreAdminDirectorySource)
          .readAdminDirectory(sessionUid);
      _requireSession();
      final mapped = FirestoreAdminDirectoryMapper.map(docs, adminUid: sessionUid);
      await verifyAdminSession();
      _requireSession();
      if (!isAdminAuthorized) throw StateError('Admin authorization ended.');
      _directory = mapped;
    } catch (error) {
      if (sessionActive) {
        _clearDirectory();
        _directoryError = error;
        if (error is FirebaseException && error.code == 'permission-denied') {
          _invalidate();
        }
      }
      rethrow;
    } finally {
      if (sessionActive) {
        _directoryLoading = false;
        notifyListeners();
      }
    }
  }

  AdminDashboardMetrics? get dashboardMetrics {
    final directory = adminDirectory;
    return directory == null ? null :
        AdminDashboardMetrics.fromRecords(directory.records);
  }

  List<PersistentNotification> _systemNotifications = const [];
  Future<void>? _systemNotificationsPending;
  bool _systemNotificationsLoaded = false;
  bool _systemNotificationsLoading = false;
  Object? _systemNotificationsError;

  List<PersistentNotification> get systemNotifications =>
      isAdminAuthorized ? _systemNotifications : const [];
  bool get isSystemNotificationsLoaded =>
      isAdminAuthorized && _systemNotificationsLoaded;
  bool get isSystemNotificationsLoading =>
      sessionActive && adminScope && _systemNotificationsLoading;
  Object? get systemNotificationsError =>
      sessionActive && adminScope ? _systemNotificationsError : null;

  void _clearSystemNotifications() {
    _systemNotifications = const [];
    _systemNotificationsLoaded = false;
  }

  Future<void> refreshSystemNotifications() {
    _requireSession();
    if (!adminScope) throw StateError('Admin scope is required.');
    if (_source is! FirestoreAdminNotificationSource) {
      throw UnsupportedError('System notifications require an admin notification source.');
    }
    return _systemNotificationsPending ??=
        Future<void>.microtask(_loadSystemNotifications)
            .whenComplete(() { _systemNotificationsPending = null; });
  }

  Future<void> _loadSystemNotifications() async {
    _requireSession();
    _clearSystemNotifications();
    _systemNotificationsLoading = true;
    _systemNotificationsError = null;
    notifyListeners();
    try {
      await verifyAdminSession();
      _requireSession();
      final docs = await (_source as FirestoreAdminNotificationSource)
          .readSystemNotifications(sessionUid);
      _requireSession();
      final mapped = FirestoreNotificationMapper.system(docs);
      await verifyAdminSession();
      _requireSession();
      if (!isAdminAuthorized) throw StateError('Admin authorization ended.');
      _systemNotifications = mapped;
      _systemNotificationsLoaded = true;
    } catch (error) {
      if (sessionActive) {
        _clearSystemNotifications();
        _systemNotificationsError = error;
        if (error is FirebaseException && error.code == 'permission-denied') {
          _invalidate();
        }
      }
      rethrow;
    } finally {
      if (sessionActive) {
        _systemNotificationsLoading = false;
        notifyListeners();
      }
    }
  }

  late final String sessionUid;
  late final StreamSubscription<String?> _subscription;
  bool _invalidated = false;
  bool _disposed = false;
  bool _loading = false;
  bool _loaded = false;
  Object? _error;
  Future<void>? _pending;
  List<MaterialItem> _materials = const [];
  List<CollectionPoint> _centres = const [];
  List<VoucherItem> _vouchers = const [];

  PersistentUserProfile? _profile;
  Future<PersistentUserProfile>? _profilePending;
  bool _profileLoading = false;
  Object? _profileError;

  PersistentUserProfile? get currentProfile => sessionActive ? _profile : null;
  UserWallet? get wallet => currentProfile?.wallet;
  bool get isProfileLoading => sessionActive && _profileLoading;
  Object? get profileError => sessionActive ? _profileError : null;

  List<PersistentRecycleRecord> _history = const [];
  Future<void>? _historyPending;
  bool _historyLoading = false;
  bool _historyLoaded = false;
  Object? _historyError;

  List<PersistentRecycleRecord> get history => sessionActive ? _history : const [];
  bool get isHistoryLoading => sessionActive && _historyLoading;
  bool get isHistoryLoaded => sessionActive && _historyLoaded;
  Object? get historyError => sessionActive ? _historyError : null;

  void _clearHistory() {
    _history = const [];
    _historyLoaded = false;
  }

  List<PersistentNotification> _inbox = const [];
  Future<void>? _inboxPending;
  bool _inboxLoading = false;
  bool _inboxLoaded = false;
  Object? _inboxError;

  List<PersistentNotification> get inbox => sessionActive ? _inbox : const [];
  bool get isInboxLoading => sessionActive && _inboxLoading;
  bool get isInboxLoaded => sessionActive && _inboxLoaded;
  Object? get inboxError => sessionActive ? _inboxError : null;
  int get unreadNotificationCount => inbox.where((item) => !item.isRead).length;

  void _clearInbox() {
    _inbox = const [];
    _inboxLoaded = false;
  }

  List<PersistentRedemption> _redemptions = const [];
  Future<void>? _redemptionPending;
  bool _redemptionLoading = false;
  bool _redemptionLoaded = false;
  Object? _redemptionError;

  List<PersistentRedemption> get redemptions =>
      sessionActive ? _redemptions : const [];
  bool get isRedemptionLoading => sessionActive && _redemptionLoading;
  bool get isRedemptionLoaded => sessionActive && _redemptionLoaded;
  Object? get redemptionError => sessionActive ? _redemptionError : null;

  void _clearRedemptions() {
    _redemptions = const [];
    _redemptionLoaded = false;
  }

  bool get sessionActive =>
      !_disposed && !_invalidated && _source.currentUid == sessionUid;
  bool get isLoading => sessionActive && _loading;
  bool get isLoaded => sessionActive && _loaded;
  Object? get loadError => sessionActive ? _error : null;

  void _requireSession() {
    if (!sessionActive) throw StateError('Repository session ended.');
  }

  void _clear() {
    _materials = const [];
    _centres = const [];
    _vouchers = const [];
    _loaded = false;
  }

  void _invalidate() {
    if (_disposed || _invalidated) return;
    _invalidated = true;
    _adminAuthorized = false;
    _clearSystemNotifications();
    _systemNotificationsLoading = false;
    _systemNotificationsError = null;
    _clearDirectory();
    _directoryLoading = false;
    _directoryError = null;
    _loading = false;
    _error = null;
    _profile = null;
    _profileError = null;
    _profileLoading = false;
    _redemptionLoading = false;
    _redemptionError = null;
    _clearRedemptions();
    _inboxLoading = false;
    _inboxError = null;
    _clearInbox();
    _historyLoading = false;
    _historyError = null;
    _clearHistory();
    _clear();
    notifyListeners();
  }

  /// Call on explicit logout or role/route changes, before switching accounts.
  /// An invalidated repository cannot be reused, even for the same UID.
  void invalidateSession() => _invalidate();

  @override
  void dispose() {
    _disposed = true;
    _adminAuthorized = false;
    _clearSystemNotifications();
    _systemNotificationsError = null;
    _clearDirectory();
    _directoryError = null;
    _clearRedemptions();
    _redemptionError = null;
    _clearInbox();
    _inboxError = null;
    _clearHistory();
    _historyError = null;
    _profile = null;
    _profileError = null;
    _clear();
    unawaited(_subscription.cancel());
    unawaited(_roleSubscription?.cancel());
    super.dispose();
  }

  @override
  List<MaterialItem> get materials => sessionActive ? _materials : const [];

  @override
  List<CollectionPoint> get centres => sessionActive ? _centres : const [];

  List<VoucherItem> get vouchers => sessionActive ? _vouchers : const [];

  @override
  Map<String, int> get materialRates => Map.unmodifiable({
    for (final item in materials.where((item) => item.isActive))
      item.name: item.pointsPerKg,
  });

  @override
  MaterialItem? materialByName(String name) {
    for (final item in materials) {
      if (item.name == name && item.isActive) return item;
    }
    return null;
  }

  /// Coalesce concurrent refreshes; publish only a complete validated catalogue.
  Future<void> refreshCatalogue() {
    _requireSession();
    return _pending ??= Future<void>.microtask(_loadCatalogue).whenComplete(() {
      _pending = null;
    });
  }

  Future<void> _loadCatalogue() async {
    _requireSession();
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _requireSession();
      final results = await Future.wait([
        _source.readCollection('materials'),
        _source.readCollection('recycling_centres'),
        _source.readCollection('vouchers'),
      ]);
      _requireSession();
      final mappedMaterials = results[0].map(
        (doc) => FirestoreCatalogueMapper.material(doc.id, doc.data),
      ).toList()..sort((a, b) => a.id.compareTo(b.id));
      final byId = {for (final item in mappedMaterials) item.id: item};
      final names = mappedMaterials.map((item) => item.name.trim().toLowerCase());
      if (byId.length != mappedMaterials.length ||
          names.toSet().length != mappedMaterials.length) {
        throw const FormatException('Duplicate material ID or name.');
      }
      final mappedCentres = results[1].map(
        (doc) => FirestoreCatalogueMapper.centre(doc.id, doc.data, byId),
      ).toList()..sort((a, b) => a.id.compareTo(b.id));
      final mappedVouchers = results[2].map(
        (doc) => FirestoreCatalogueMapper.voucher(doc.id, doc.data),
      ).toList()..sort((a, b) => a.id.compareTo(b.id));
      _requireSession();
      _materials = List.unmodifiable(mappedMaterials);
      _centres = List.unmodifiable(mappedCentres);
      _vouchers = List.unmodifiable(mappedVouchers);
      _loaded = true;
    } catch (error) {
      if (sessionActive) {
        _clear();
        _error = error;
      }
      rethrow;
    } finally {
      if (sessionActive) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  @override
  Future<List<MaterialItem>> fetchMaterials() async {
    await refreshCatalogue();
    _requireSession();
    return materials;
  }

  @override
  Future<List<CollectionPoint>> fetchCentres() async {
    await refreshCatalogue();
    _requireSession();
    return centres;
  }

  Future<List<VoucherItem>> fetchVouchers() async {
    await refreshCatalogue();
    _requireSession();
    return vouchers;
  }

  @override
  Future<MaterialItem?> fetchMaterialByName(String name) async {
    await refreshCatalogue();
    _requireSession();
    return materialByName(name);
  }

  /// A failed read must not expose stale spendable points.
  Future<PersistentUserProfile> refreshOwnProfile() {
    _requireUserScope();
    if (_source is! FirestoreUserSource) {
      throw UnsupportedError('Own-profile reads require a user data source.');
    }
    return _profilePending ??= Future<PersistentUserProfile>.microtask(
      _loadOwnProfile,
    ).whenComplete(() { _profilePending = null; });
  }

  Future<PersistentUserProfile> _loadOwnProfile() async {
    _requireSession();
    _profile = null;
    _profileLoading = true;
    _profileError = null;
    notifyListeners();
    try {
      _requireSession();
      final document = await (_source as FirestoreUserSource)
          .readOwnProfile(sessionUid);
      _requireSession();
      if (document == null) throw StateError('User profile missing.');
      if (document.id != sessionUid) {
        throw StateError('Profile owner mismatch.');
      }
      final mapped = FirestoreUserMapper.profile(document.id, document.data);
      _requireSession();
      _profile = mapped;
      return mapped;
    } catch (error) {
      if (sessionActive) {
        _profile = null;
        _profileError = error;
      }
      rethrow;
    } finally {
      if (sessionActive) {
        _profileLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> refreshOwnHistory() {
    _requireUserScope();
    if (_source is! FirestoreRecordSource) {
      throw UnsupportedError('History reads require a record data source.');
    }
    return _historyPending ??= Future<void>.microtask(_loadOwnHistory)
        .whenComplete(() { _historyPending = null; });
  }

  Future<void> _loadOwnHistory() async {
    _requireSession();
    _clearHistory();
    _historyLoading = true;
    _historyError = null;
    notifyListeners();
    try {
      _requireSession();
      final docs = await (_source as FirestoreRecordSource)
          .readOwnRecords(sessionUid);
      _requireSession();
      final mapped = docs.map((doc) => FirestoreRecordMapper.record(
        doc.id, doc.data, ownerUid: sessionUid,
      )).toList()..sort((a, b) {
        final order = b.createdAt.compareTo(a.createdAt);
        return order == 0 ? a.id.compareTo(b.id) : order;
      });
      if (mapped.map((record) => record.id).toSet().length != mapped.length) {
        throw const FormatException('Duplicate record ID.');
      }
      _requireSession();
      _history = List.unmodifiable(mapped);
      _historyLoaded = true;
    } catch (error) {
      if (sessionActive) {
        _clearHistory();
        _historyError = error;
      }
      rethrow;
    } finally {
      if (sessionActive) {
        _historyLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> refreshOwnNotifications() {
    _requireUserScope();
    if (_source is! FirestoreNotificationSource) {
      throw UnsupportedError('Inbox reads require a notification data source.');
    }
    return _inboxPending ??= Future<void>.microtask(_loadOwnNotifications)
        .whenComplete(() { _inboxPending = null; });
  }

  Future<void> _loadOwnNotifications() async {
    _requireSession();
    _clearInbox();
    _inboxLoading = true;
    _inboxError = null;
    notifyListeners();
    try {
      _requireSession();
      final docs = await (_source as FirestoreNotificationSource)
          .readOwnNotifications(sessionUid);
      _requireSession();
      final mapped = FirestoreNotificationMapper.merge(docs, ownerUid: sessionUid);
      _requireSession();
      _inbox = mapped;
      _inboxLoaded = true;
    } catch (error) {
      if (sessionActive) {
        _clearInbox();
        _inboxError = error;
      }
      rethrow;
    } finally {
      if (sessionActive) {
        _inboxLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> refreshOwnRedemptions() {
    _requireUserScope();
    if (_source is! FirestoreRedemptionSource) {
      throw UnsupportedError('Redemption reads require a redemption data source.');
    }
    return _redemptionPending ??= Future<void>.microtask(_loadOwnRedemptions)
        .whenComplete(() { _redemptionPending = null; });
  }

  Future<void> _loadOwnRedemptions() async {
    _requireSession();
    _clearRedemptions();
    _redemptionLoading = true;
    _redemptionError = null;
    notifyListeners();
    try {
      _requireSession();
      final docs = await (_source as FirestoreRedemptionSource)
          .readOwnRedemptions(sessionUid);
      _requireSession();
      final mapped = docs.map((doc) => FirestoreRedemptionMapper.redemption(
        doc.id, doc.data, ownerUid: sessionUid,
      )).toList()..sort((a, b) {
        final order = b.redeemedAt.compareTo(a.redeemedAt);
        return order == 0 ? a.id.compareTo(b.id) : order;
      });
      if (mapped.map((item) => item.id).toSet().length != mapped.length ||
          mapped.map((item) => item.operationId).toSet().length != mapped.length ||
          mapped.map((item) => item.code).toSet().length != mapped.length) {
        throw const FormatException('Duplicate redemption ID, operation or code.');
      }
      _requireSession();
      _redemptions = List.unmodifiable(mapped);
      _redemptionLoaded = true;
    } catch (error) {
      if (sessionActive) {
        _clearRedemptions();
        _redemptionError = error;
      }
      rethrow;
    } finally {
      if (sessionActive) {
        _redemptionLoading = false;
        notifyListeners();
      }
    }
  }

  Future<List<PersistentRedemption>> fetchOwnRedemptions() async {
    await refreshOwnRedemptions();
    _requireSession();
    return redemptions;
  }

  Never _notReady(String operation) {
    _requireSession();
    throw UnsupportedError('$operation is not enabled in the current repository slice.');
  }

  List<PersistentRecycleRecord> get _visibleRecords =>
      adminScope ? (adminDirectory?.records ?? const []) : history;

  @override
  List<RecycleRecord> get records => List.unmodifiable(
    _visibleRecords.map((record) => record.toLegacyRecord()),
  );
  @override
  List<AppNotification> get notifications => List.unmodifiable(
    (adminScope ? systemNotifications : inbox).map((item) => item.toLegacy()),
  );
  @override
  List<CycloUser> get users {
    if (adminScope) {
      return List.unmodifiable((adminDirectory?.users ?? const <PersistentUserProfile>[])
          .map((profile) => profile.legacyUser));
    }
    final profile = currentProfile;
    return profile == null ? const [] : List.unmodifiable([profile.legacyUser]);
  }
  @override
  List<AdminAccount> get admins => List.unmodifiable(
    (adminDirectory?.admins ?? const <PersistentAdminProfile>[])
        .map((profile) => profile.legacyAdmin),
  );

  @override
  List<RecycleRecord> recordsForUser(String userId) {
    if (adminScope) {
      return List.unmodifiable(records.where((record) => record.userId == userId));
    }
    return sessionActive && userId == sessionUid ? records : const [];
  }
  @override
  List<AppNotification> notificationsForUser(String userId) {
    if (adminScope) {
      return List.unmodifiable(systemNotifications.where((item) =>
          item.recipientUid == null || item.recipientUid == userId)
          .map((item) => item.toLegacy()));
    }
    return sessionActive && userId == sessionUid ? notifications : const [];
  }
  @override
  RecycleRecord? recordById(String id) {
    for (final record in _visibleRecords) {
      if (record.id == id) return record.toLegacyRecord();
    }
    return null;
  }

  @override
  Future<List<RecycleRecord>> fetchRecords() async {
    if (!adminScope) return fetchRecordsForUser(sessionUid);
    await refreshAdminDirectory();
    _requireSession();
    return records;
  }
  @override
  Future<List<RecycleRecord>> fetchRecordsForUser(String userId) async {
    _requireSession();
    if (adminScope) {
      await refreshAdminDirectory();
      _requireSession();
      return recordsForUser(userId);
    }
    if (userId != sessionUid) throw StateError('Record owner mismatch.');
    await refreshOwnHistory();
    _requireSession();
    return records;
  }
  @override
  Future<List<AppNotification>> fetchNotifications() async {
    if (adminScope) {
      await refreshSystemNotifications();
    } else {
      await refreshOwnNotifications();
    }
    _requireSession();
    return notifications;
  }
  @override
  Future<List<CycloUser>> fetchUsers() async {
    if (!adminScope) _notReady('fetchUsers');
    await refreshAdminDirectory();
    _requireSession();
    return users;
  }
  @override
  Future<List<AdminAccount>> fetchAdmins() async {
    if (!adminScope) _notReady('fetchAdmins');
    await refreshAdminDirectory();
    _requireSession();
    return admins;
  }
  @override
  Future<RecycleRecord?> fetchRecordById(String id) async {
    if (adminScope) {
      await refreshAdminDirectory();
    } else {
      await refreshOwnHistory();
    }
    _requireSession();
    return recordById(id);
  }

  @override
  AdminAccount? authenticateAdmin(String username, String password) =>
      _notReady('Use FirebaseIdentityService for authentication');

  @override
  Future<void> createUser(CycloUser user) async => _notReady('createUser');
  @override
  Future<void> updateUser(CycloUser user) async => _notReady('updateUser');
  @override
  Future<void> deleteUser(String username) async => _notReady('deleteUser');
  @override
  Future<void> createAdmin(AdminAccount admin) async => _notReady('createAdmin');
  @override
  Future<void> updateAdmin(AdminAccount admin) async => _notReady('updateAdmin');
  @override
  Future<void> deleteAdmin(String username) async => _notReady('deleteAdmin');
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
  }) async => _notReady('createSubmission');
  @override
  Future<void> approveSubmission({
    required String recordId,
    required String verifiedBy,
    required double verifiedWeight,
    required String verifiedMaterial,
  }) async => _notReady('approveSubmission');
  @override
  Future<void> rejectSubmission({
    required String recordId,
    required String verifiedBy,
    required String reason,
  }) async => _notReady('rejectSubmission');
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
  }) async => _notReady('updateSubmission');
  @override
  Future<void> deleteSubmission(String recordId, {required String deletedBy})
      async => _notReady('deleteSubmission');
  @override
  Future<void> createCentre(CollectionPoint centre) async =>
      _notReady('createCentre');
  @override
  Future<void> updateCentre(CollectionPoint centre) async =>
      _notReady('updateCentre');
  @override
  Future<void> deleteCentre(String centreId) async => _notReady('deleteCentre');
  @override
  Future<void> createMaterial(MaterialItem material) async =>
      _notReady('createMaterial');
  @override
  Future<void> updateMaterial(MaterialItem material) async =>
      _notReady('updateMaterial');
  @override
  Future<void> deleteMaterial(String materialId) async =>
      _notReady('deleteMaterial');
  @override
  Future<void> sendAnnouncement({required String title, required String message})
      async => _notReady('sendAnnouncement');
  /// A successful transaction is authoritative. Refresh separately; do not
  /// report a committed write as rolled back if the subsequent read fails.
  Future<void> _writeNotificationState(String notificationId, {required bool hide}) async {
    _requireSession();
    if (adminScope || _source is! FirestoreNotificationStateWriter) {
      _notReady('Personal notification state write');
    }
    if (notificationId.trim().isEmpty || notificationId.contains('/')) {
      throw ArgumentError('Invalid notification ID.');
    }
    await (_source as FirestoreNotificationStateWriter)
        .writeOwnNotificationState(sessionUid, notificationId, hide: hide);
    if (!sessionActive) return;
    // A read begun before commit may contain the old state. Let it finish,
    // then request a new server snapshot.
    final previous = _inboxPending;
    if (previous != null) {
      try { await previous; } catch (_) { /* Retry with fresh server read. */ }
    }
    if (!sessionActive) return;
    try {
      await refreshOwnNotifications();
    } catch (_) {
      // The write succeeded. The refresh already cleared stale cache and
      // exposes inboxError for the UI to offer a refresh retry.
    }
  }

  @override
  Future<void> markNotificationRead(String notificationId) =>
      _writeNotificationState(notificationId, hide: false);

  @override
  Future<void> deleteNotification(String notificationId) =>
      _writeNotificationState(notificationId, hide: true);
}
