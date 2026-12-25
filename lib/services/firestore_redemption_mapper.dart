import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/persistent_redemption.dart';

class FirestoreRedemptionMapper {
  const FirestoreRedemptionMapper._();

  static String _text(Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('Invalid redemption field: $key');
    }
    return value;
  }

  static DateTime _timestamp(Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value is! Timestamp) {
      throw FormatException('Invalid redemption timestamp: $key');
    }
    return value.toDate();
  }

  static PersistentRedemption redemption(
    String id, Map<String, dynamic> data, {required String ownerUid}
  ) {
    if (id.trim().isEmpty || id.contains('/') ||
        ownerUid.trim().isEmpty || ownerUid.contains('/') ||
        data['user_id'] != ownerUid) {
      throw const FormatException('Invalid redemption ID or owner.');
    }
    final spent = data['points_spent'];
    if (spent is! int || spent <= 0) {
      throw const FormatException('Invalid redemption cost.');
    }
    final redeemedAt = _timestamp(data, 'redeemed_at');
    final expiresAt = _timestamp(data, 'expires_at');
    if (!expiresAt.isAfter(redeemedAt)) {
      throw const FormatException('Invalid redemption expiry.');
    }
    return PersistentRedemption(
      id: id, userId: ownerUid,
      voucherId: _text(data, 'voucher_id'),
      voucherName: _text(data, 'voucher_name'),
      merchant: _text(data, 'merchant'),
      pointsSpent: spent, code: _text(data, 'code'),
      redeemedAt: redeemedAt, expiresAt: expiresAt,
      operationId: _text(data, 'operation_id'),
    );
  }
}
