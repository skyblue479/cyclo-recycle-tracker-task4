import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/persistent_recycle_record.dart';

class FirestoreRecordMapper {
  const FirestoreRecordMapper._();

  static Never _invalid(String key) =>
      throw FormatException('Invalid recycling record field: $key');

  static String? _text(Map<String, dynamic> d, String key,
      {bool nullable = false, bool allowEmpty = false}) {
    final v = d[key];
    if (v == null && nullable) return null;
    if (v is! String || (!allowEmpty && v.trim().isEmpty)) _invalid(key);
    return v;
  }

  static int _points(Map<String, dynamic> d, String key) {
    final v = d[key];
    if (v is! int || v < 0) _invalid(key);
    return v;
  }

  static double? _weight(Map<String, dynamic> d, String key,
      {bool nullable = false}) {
    final v = d[key];
    if (v == null && nullable) return null;
    if (v is! num || !v.isFinite || v <= 0 || v > 1000) _invalid(key);
    return v.toDouble();
  }

  static DateTime? _time(Map<String, dynamic> d, String key,
      {bool nullable = false}) {
    final v = d[key];
    if (v == null && nullable) return null;
    if (v is! Timestamp) _invalid(key);
    return v.toDate();
  }

  static PersistentRecycleRecord record(String id, Map<String, dynamic> d,
      {required String ownerUid}) {
    if (id.isEmpty || id.contains('/')) _invalid('document ID');
    if (d['user_id'] != ownerUid || ownerUid.isEmpty) {
      _invalid('user_id');
    }
    if (d['is_deleted'] != false) _invalid('is_deleted');
    final status = _text(d, 'status')!;
    if (!const ['PENDING', 'APPROVED', 'REJECTED'].contains(status)) {
      _invalid('status');
    }
    final credited = d['points_credited'];
    if (credited is! bool || credited != (status == 'APPROVED')) {
      _invalid('points_credited');
    }
    final awarded = _points(d, 'awarded_points');
    if (!credited && awarded != 0) _invalid('awarded_points');
    final verifiedMaterialId = _text(d, 'verified_material_id', nullable: true);
    final verifiedMaterial = _text(d, 'verified_material_name', nullable: true);
    final verifiedCentreId = _text(d, 'verified_centre_id', nullable: true);
    final verifiedCentre = _text(d, 'verified_centre_name', nullable: true);
    final verifiedWeight = _weight(d, 'verified_weight_kg', nullable: true);
    final verifiedBy = _text(d, 'verified_by', nullable: true);
    final verifiedAt = _time(d, 'verified_at', nullable: true);
    final rejection = _text(d, 'rejection_reason', nullable: true);
    if ((verifiedMaterialId == null) != (verifiedMaterial == null) ||
        (verifiedCentreId == null) != (verifiedCentre == null)) {
      _invalid('verified reference pair');
    }
    if (status == 'APPROVED' && (verifiedMaterialId == null ||
        verifiedWeight == null || verifiedBy == null || verifiedAt == null)) {
      _invalid('approval metadata');
    }
    if (status == 'REJECTED' && (rejection == null ||
        verifiedBy == null || verifiedAt == null)) {
      _invalid('rejection metadata');
    }
    final evidencePath = _text(d, 'evidence_path', nullable: true);
    if (status == 'APPROVED' && evidencePath == null) {
      _invalid('approval requires evidence reference');
    }
    return PersistentRecycleRecord(
      id: id, userId: ownerUid, userName: _text(d, 'user_name_snapshot')!,
      materialId: _text(d, 'submitted_material_id')!,
      material: _text(d, 'submitted_material_name')!,
      centreId: _text(d, 'submitted_centre_id')!,
      centre: _text(d, 'submitted_centre_name')!,
      weight: _weight(d, 'submitted_weight_kg')!,
      estimatedPoints: _points(d, 'estimated_points'),
      createdAt: _time(d, 'created_at')!,
      evidencePath: evidencePath,
      evidenceName: _text(d, 'evidence_name', nullable: true),
      status: status, verifiedMaterialId: verifiedMaterialId,
      verifiedMaterial: verifiedMaterial, verifiedCentreId: verifiedCentreId,
      verifiedCentre: verifiedCentre, verifiedWeight: verifiedWeight,
      awardedPoints: awarded, pointsCredited: credited,
      rejectionReason: rejection, verifiedBy: verifiedBy, verifiedAt: verifiedAt,
      adminNotes: _text(d, 'admin_notes', allowEmpty: true)!,
    );
  }
}
