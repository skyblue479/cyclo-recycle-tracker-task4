// Development-only profile probe. Use dummy credentials only.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../firebase_options.dart';
import '../services/firebase_identity_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  if (Firebase.app().options.projectId != 'cyclo-database-5cc2d') {
    throw StateError('Unexpected Firebase project.');
  }
  await FirebaseAuth.instance.signOut();
  runApp(const MaterialApp(home: IdentityProbe()));
}

class IdentityProbe extends StatefulWidget {
  const IdentityProbe({super.key});

  @override
  State<IdentityProbe> createState() => _IdentityProbeState();
}

class _IdentityProbeState extends State<IdentityProbe> {
  final _service = FirebaseIdentityService();
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _messages = <String>[];
  bool _busy = false;

  void _log(String message) {
    debugPrint(message);
    if (mounted) setState(() => _messages.add(message));
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _messages.clear();
    });
    try {
      await operation();
    } on FirebaseException catch (e) {
      _log('FAIL: ${e.plugin}/${e.code}');
      if (e.code == 'permission-denied') {
        _log('Check deployed rules or choose another username. Existing Auth credentials may still be valid.');
      }
    } on ArgumentError {
      _log('FAIL: invalid profile fields. Use a name and a 3–30 character username.');
    } catch (e) {
      _log('FAIL: ${e.runtimeType}');
    } finally {
      _password.clear();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showProfile() async {
    final role = await _service.activeAdminDisplayName();
    if (role != null) {
      _log('Active admin role: $role');
      _log('Dedicated admin account; no normal user profile required.');
      return;
    }
    final profile = await _service.loadProfile();
    if (profile == null) {
      _log('Authenticated, but profile missing. Enter name and username, then Complete profile.');
      return;
    }
    _log('PASS: profile retrieved from Firestore server');
    _log('Username: ${profile.username}');
    final snap = await FirebaseFirestore.instance.collection('users').doc(profile.uid)
        .get(const GetOptions(source: Source.server));
    final data = snap.data()!;
    _log('Wallet: earned=${data['earned_points']}, spent=${data['spent_points']}, available=${data['available_points']}');
    _log('PASS: no active admin role');
  }

  Future<void> _register() async {
    FirebaseIdentityService.validateProfile(_name.text, _username.text);
    await _service.signOut();
    await _service.registerCredentials(_email.text, _password.text);
    _log('PASS: Firebase Auth account created');
    await _service.completeProfile(fullName: _name.text, username: _username.text);
    _log('PASS: profile and username reservation committed');
    await _showProfile();
  }

  Future<void> _login() async {
    await _service.signOut();
    await _service.signIn(_email.text, _password.text);
    _log('PASS: email/password authenticated');
    await _showProfile();
  }

  Future<void> _complete() async {
    await _service.completeProfile(fullName: _name.text, username: _username.text);
    _log('PASS: profile available');
    await _showProfile();
  }

  // Verify a role-gated server query without printing private profile data.
  Future<void> _verifyAdminAccess() async {
    if (_service.currentUser == null) throw StateError('Sign in first.');
    final role = await _service.activeAdminDisplayName();
    final activeAdmin = role != null;
    _log(activeAdmin ? 'Active admin role: $role' : 'No active admin role');
    try {
      await FirebaseFirestore.instance.collection('users').limit(1).get(
        const GetOptions(source: Source.server),
      );
      _log(activeAdmin
          ? 'PASS: admin-only user listing allowed'
          : 'FAIL: non-admin user listing unexpectedly allowed');
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
      _log(activeAdmin
          ? 'FAIL: active admin user listing denied'
          : 'PASS: non-admin user listing denied');
    }
  }

  Future<void> _verifyWalletProtection() async {
    final profile = await _service.loadProfile();
    if (profile == null) throw StateError('Profile missing.');
    final ref = FirebaseFirestore.instance.collection('users').doc(profile.uid);
    // Attempt a no-op write: even an unchanged balance must be denied in C2.
    final snapshot = await ref.get(const GetOptions(source: Source.server));
    try {
      await ref.update({'available_points': snapshot.data()!['available_points']});
      _log('FAIL: wallet update unexpectedly allowed');
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
      _log('PASS: direct wallet update denied');
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('CYCLO — C2 Identity Probe')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.all(24),
            shrinkWrap: true,
            children: [
              const Text('Development only. Use dummy accounts and unique test passwords. Registration writes a real Auth account and Firestore profile.'),
              for (final field in [
                (_name, 'Full name'),
                (_username, 'Username'),
                (_email, 'Email'),
                (_password, 'Password'),
              ])
                TextField(
                  controller: field.$1,
                  enabled: !_busy,
                  obscureText: field.$1 == _password,
                  decoration: InputDecoration(labelText: field.$2),
                ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(onPressed: _busy ? null : () => _run(_register), child: const Text('Register')),
                  OutlinedButton(onPressed: _busy ? null : () => _run(_login), child: const Text('Sign in')),
                  OutlinedButton(onPressed: _busy ? null : () => _run(_complete), child: const Text('Complete profile')),
                  OutlinedButton(onPressed: _busy ? null : () => _run(_verifyWalletProtection), child: const Text('Test wallet protection')),
                  OutlinedButton(onPressed: _busy ? null : () => _run(_verifyAdminAccess), child: const Text('Test admin access')),
                  OutlinedButton(onPressed: _busy ? null : () => _run(() async {
                    await _service.signOut();
                    _log('PASS: signed out');
                  }), child: const Text('Sign out')),
                ],
              ),
              const SizedBox(height: 16),
              SelectableText(_messages.join('\n')),
            ],
          ),
        ),
      ),
    );
  }
}
