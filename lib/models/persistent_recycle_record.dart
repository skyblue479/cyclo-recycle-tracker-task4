import 'dart:typed_data';

import 'recycle_record.dart';

/// Immutable server snapshot; legacy mutable UI records are defensive copies.
class PersistentRecycleRecord {
  final String id;
  final String userId;
  final String userName;
  final String materialId;
  final String material;
  final String centreId;
  final String centre;
  final double weight;
  final int estimatedPoints;
  final DateTime createdAt;
  final String? evidencePath;
  bool get hasEvidenceReference => evidencePath != null;
  final String? evidenceName;
  final String status;
  final String? verifiedMaterialId;
  final String? verifiedMaterial;
  final String? verifiedCentreId;
  final String? verifiedCentre;
  final double? verifiedWeight;
  final int awardedPoints;
  final bool pointsCredited;
  final String? rejectionReason;
  final String? verifiedBy;
  final DateTime? verifiedAt;
  final String adminNotes;

  const PersistentRecycleRecord({
    required this.id, required this.userId, required this.userName,
    required this.materialId, required this.material, required this.centreId,
    required this.centre, required this.weight, required this.estimatedPoints,
    required this.createdAt, required this.evidencePath, this.evidenceName,
    required this.status, this.verifiedMaterialId, this.verifiedMaterial,
    this.verifiedCentreId, this.verifiedCentre, this.verifiedWeight,
    required this.awardedPoints, required this.pointsCredited,
    this.rejectionReason, this.verifiedBy, this.verifiedAt,
    required this.adminNotes,
  });

  /// Evidence bytes are intentionally not downloaded in D5.2.
  RecycleRecord toLegacyRecord() => RecycleRecord(
    id: id, userId: userId, userName: userName, material: material,
    weight: weight, points: estimatedPoints, date: createdAt,
    collectionPoint: verifiedCentre ?? centre,
    evidence: Uint8List(0), evidenceName: evidenceName,
    status: status[0] + status.substring(1).toLowerCase(),
    verifiedWeight: verifiedWeight, verifiedMaterial: verifiedMaterial,
    awardedPoints: status == 'PENDING' ? null : awardedPoints,
    rejectionReason: rejectionReason, verifiedBy: verifiedBy,
    verifiedAt: verifiedAt, pointsCredited: pointsCredited,
    adminNotes: adminNotes,
  );
}
