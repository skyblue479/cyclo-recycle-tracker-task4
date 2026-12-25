import 'user.dart';

/// Server-persisted wallet snapshot. No local calculation of spendable points.
class UserWallet {
  final int earnedPoints;
  final int spentPoints;
  final int availablePoints;

  const UserWallet({
    required this.earnedPoints,
    required this.spentPoints,
    required this.availablePoints,
  });
}

class PersistentUserProfile {
  final String uid;
  final String fullName;
  final String username;
  final String email;
  final UserWallet wallet;

  const PersistentUserProfile({
    required this.uid,
    required this.fullName,
    required this.username,
    required this.email,
    required this.wallet,
  });

  /// Compatibility with existing UI; never supply an Auth password.
  CycloUser get legacyUser => CycloUser(
    uid: uid,
    fullName: fullName,
    username: username,
    email: email,
    password: '',
  );
}
