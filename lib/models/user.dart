class CycloUser {
  final String? uid;
  final String fullName;
  final String username;
  final String email;
  final String password;

  const CycloUser({
    this.uid,
    required this.fullName,
    required this.username,
    required this.email,
    required this.password,
  });
}
