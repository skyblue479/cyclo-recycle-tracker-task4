import '../models/persistent_user_profile.dart';

class FirestoreUserMapper {
  const FirestoreUserMapper._();

  static String _text(Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('Invalid user profile field: $key');
    }
    return value;
  }

  static int _counter(Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value is! int || value < 0) {
      throw FormatException('Invalid wallet counter: $key');
    }
    return value;
  }

  static PersistentUserProfile profile(String uid, Map<String, dynamic> data) {
    if (uid.trim().isEmpty || uid.contains('/')) {
      throw const FormatException('Invalid user document ID.');
    }
    final username = _text(data, 'username');
    if (username != data['username_normalized'] ||
        !RegExp(r'^[a-z0-9_][a-z0-9_-]{2,29}$').hasMatch(username)) {
      throw const FormatException('Invalid normalized username.');
    }
    final earned = _counter(data, 'earned_points');
    final spent = _counter(data, 'spent_points');
    final available = _counter(data, 'available_points');
    if (earned - spent != available) {
      throw const FormatException('Wallet invariant failed.');
    }
    return PersistentUserProfile(
      uid: uid,
      fullName: _text(data, 'full_name'),
      username: username,
      email: _text(data, 'email'),
      wallet: UserWallet(
        earnedPoints: earned,
        spentPoints: spent,
        availablePoints: available,
      ),
    );
  }
}
