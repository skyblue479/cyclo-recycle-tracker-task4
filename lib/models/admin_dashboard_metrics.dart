import '../models/persistent_recycle_record.dart';

/// Metrics for the currently loaded, non-deleted submission snapshot.
class AdminDashboardMetrics {
  final int pending;
  final int approved;
  final int rejected;
  final int totalSubmissions;
  final double verifiedWeight;
  final int pointsCredited;

  const AdminDashboardMetrics({
    required this.pending, required this.approved, required this.rejected,
    required this.totalSubmissions, required this.verifiedWeight,
    required this.pointsCredited,
  });

  factory AdminDashboardMetrics.fromRecords(List<PersistentRecycleRecord> records) {
    var pending = 0, approved = 0, rejected = 0, points = 0;
    var weight = 0.0;
    for (final record in records) {
      if (record.status == 'PENDING') {
        pending++;
      } else if (record.status == 'REJECTED') {
        rejected++;
      } else if (record.status == 'APPROVED' && record.pointsCredited) {
        approved++;
        weight += record.verifiedWeight ?? record.weight;
        points += record.awardedPoints;
      }
    }
    return AdminDashboardMetrics(
      pending: pending, approved: approved, rejected: rejected,
      totalSubmissions: records.length, verifiedWeight: weight,
      pointsCredited: points,
    );
  }
}
