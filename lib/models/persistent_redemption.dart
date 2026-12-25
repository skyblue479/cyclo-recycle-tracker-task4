/// Immutable historical voucher redemption, independent of current catalogue.
class PersistentRedemption {
  final String id;
  final String userId;
  final String voucherId;
  final String voucherName;
  final String merchant;
  final int pointsSpent;
  final String code;
  final DateTime redeemedAt;
  final DateTime expiresAt;
  final String operationId;

  const PersistentRedemption({
    required this.id,
    required this.userId,
    required this.voucherId,
    required this.voucherName,
    required this.merchant,
    required this.pointsSpent,
    required this.code,
    required this.redeemedAt,
    required this.expiresAt,
    required this.operationId,
  });

  bool isExpiredAt(DateTime now) => !now.isBefore(expiresAt);
}
