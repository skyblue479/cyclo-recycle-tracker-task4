import 'dart:typed_data';

class RecycleRecord {
  final String id;
  final String userId;
  final String userName;
  final String material;
  final double weight;
  final int points;
  final DateTime date;
  String collectionPoint;
  final Uint8List evidence;
  final String? evidenceName;
  String status;
  double? verifiedWeight;
  String? verifiedMaterial;
  int? awardedPoints;
  String? rejectionReason;
  String? verifiedBy;
  DateTime? verifiedAt;
  bool pointsCredited;
  String adminNotes;

  RecycleRecord({
    this.id = '',
    this.userId = 'demo-user',
    this.userName = 'Demo Recycler',
    required this.material,
    required this.weight,
    required this.points,
    required this.date,
    required this.collectionPoint,
    required this.evidence,
    this.evidenceName,
    this.status = 'Pending',
    this.verifiedWeight,
    this.verifiedMaterial,
    this.awardedPoints,
    this.rejectionReason,
    this.verifiedBy,
    this.verifiedAt,
    this.pointsCredited = false,
    this.adminNotes = '',
  });

  double get effectiveWeight => verifiedWeight ?? weight;
  String get effectiveMaterial => verifiedMaterial ?? material;
  int get effectivePoints => awardedPoints ?? points;
  bool get hasEvidence => evidence.isNotEmpty;
  bool get isApproved => status.toLowerCase() == 'approved';
  bool get isPending => status.toLowerCase() == 'pending';
  bool get isRejected => status.toLowerCase() == 'rejected';
}
