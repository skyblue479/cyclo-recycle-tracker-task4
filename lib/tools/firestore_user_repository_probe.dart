// D5.5 development probe: live private repository reads, no database writes.
// Run on a separate web origin and use a dedicated test account.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../firebase_options.dart';
import '../services/firestore_cyclo_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  if (Firebase.app().options.projectId != 'cyclo-database-5cc2d') {
    throw StateError('Unexpected Firebase project.');
  }
  runApp(const MaterialApp(home: UserRepositoryProbe()));
}

class UserRepositoryProbe extends StatefulWidget {
  const UserRepositoryProbe({super.key});

  @override
  State<UserRepositoryProbe> createState() => _UserRepositoryProbeState();
}

class _UserRepositoryProbeState extends State<UserRepositoryProbe> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _messages = <String>[];
  bool _busy = false;
  int _passed = 0;

  void _log(String message) {
    debugPrint(message);
    if (mounted) setState(() => _messages.add(message));
  }

  void _check(bool condition, String label) {
    _log('${condition ? 'PASS' : 'FAIL'}: $label');
    if (!condition) throw StateError('D5.5 assertion failed.');
    _passed++;
  }

  Future<void> _run() async {
    if (_busy) return;
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) return;
    setState(() {
      _busy = true;
      _messages.clear();
      _passed = 0;
    });
    _password.clear();
    _email.clear();
    final auth = FirebaseAuth.instance;
    FirestoreCycloRepository? first;
    FirestoreCycloRepository? second;
    try {
      _log('Project: ${Firebase.app().options.projectId}');
      await auth.signOut();
      await auth.signInWithEmailAndPassword(email: email, password: password);
      final uid = auth.currentUser!.uid;
      final db = FirebaseFirestore.instance;
      const options = GetOptions(source: Source.server);
      final role = await db.collection('admins').doc(uid).get(options);
      _check(!role.metadata.isFromCache && role.data()?['is_active'] != true,
          'D5.5-01 Authenticated normal user (not active admin)');

      final repo = FirestoreCycloRepository();
      first = repo;
      _check(repo.sessionActive && repo.currentProfile == null &&
          repo.wallet == null && repo.history.isEmpty && repo.inbox.isEmpty &&
          repo.redemptions.isEmpty, 'D5.5-02 No demo private data');

      _log('Reading owner profile...');
      final profile = await repo.refreshOwnProfile();
      _check(profile.uid == uid && repo.users.single.uid == uid &&
          repo.users.single.password.isEmpty, 'D5.5-03 Owner profile retrieved');
      final wallet = profile.wallet;
      _check(wallet.availablePoints == wallet.earnedPoints - wallet.spentPoints &&
          wallet.availablePoints >= 0 && wallet.spentPoints >= 0,
          'D5.5-04 Wallet invariant valid (earned=${wallet.earnedPoints}, spent=${wallet.spentPoints}, available=${wallet.availablePoints})');

      _log('Reading owner recycling history...');
      await repo.refreshOwnHistory();
      _check(repo.isHistoryLoaded && repo.historyError == null &&
          repo.history.every((item) => item.userId == uid),
          'D5.5-05 Owner history server query: ${repo.history.length} documents');

      _log('Reading personal, broadcast and notification-state queries...');
      await repo.refreshOwnNotifications();
      _check(repo.isInboxLoaded && repo.inboxError == null &&
          repo.inbox.every((item) => item.recipientUid == null || item.recipientUid == uid) &&
          repo.unreadNotificationCount == repo.inbox.where((item) => !item.isRead).length,
          'D5.5-06 Inbox server queries: ${repo.inbox.length} visible, ${repo.unreadNotificationCount} unread');

      _log('Reading owner redemption history...');
      await repo.refreshOwnRedemptions();
      _check(repo.isRedemptionLoaded && repo.redemptionError == null &&
          repo.redemptions.every((item) => item.userId == uid),
          'D5.5-07 Redemption server query: ${repo.redemptions.length} documents');

      final foreignUid = uid == 'd55-other' ? 'd55-other-2' : 'd55-other';
      var rejected = false;
      try {
        await repo.fetchRecordsForUser(foreignUid);
      } on StateError {
        rejected = true;
      }
      _check(rejected && repo.recordsForUser(foreignUid).isEmpty &&
          repo.notificationsForUser(foreignUid).isEmpty,
          'D5.5-08 Foreign UID rejected by repository');

      for (final name in ['users', 'records', 'notifications', 'redemptions']) {
        var denied = false;
        try {
          await db.collection(name).limit(1).get(options);
        } on FirebaseException catch (error) {
          if (error.code != 'permission-denied') rethrow;
          denied = true;
        }
        if (!denied) throw StateError('Unscoped query unexpectedly allowed: $name');
      }
      _check(true, 'D5.5-09 Firestore denies all four unscoped private queries');

      await auth.signOut();
      _check(!repo.sessionActive && repo.currentProfile == null &&
          repo.wallet == null && repo.records.isEmpty &&
          repo.notifications.isEmpty && repo.redemptions.isEmpty,
          'D5.5-10 Sign-out hides all private caches');
      repo.invalidateSession();
      await auth.signInWithEmailAndPassword(email: email, password: password);
      _check(!repo.sessionActive && repo.currentProfile == null &&
          repo.history.isEmpty && repo.inbox.isEmpty && repo.redemptions.isEmpty,
          'D5.5-11 Invalidated repository cannot be reused after re-login');

      final fresh = FirestoreCycloRepository();
      second = fresh;
      await fresh.refreshOwnProfile();
      await fresh.refreshOwnHistory();
      await fresh.refreshOwnNotifications();
      await fresh.refreshOwnRedemptions();
      _check(fresh.currentProfile?.uid == uid && fresh.isHistoryLoaded &&
          fresh.isInboxLoaded && fresh.isRedemptionLoaded,
          'D5.5-12 Fresh repository reloads all private datasets');
      _log('D5.5 SUMMARY: $_passed/12 checks passed');
      if (fresh.history.isEmpty || fresh.inbox.isEmpty || fresh.redemptions.isEmpty) {
        _log('NOTE: empty datasets verify query access, not populated document mapping.');
      }
    } on FirebaseException catch (error) {
      _log('FAIL: ${error.plugin}/${error.code}');
    } catch (error) {
      _log('FAIL: ${error.runtimeType}; review preceding checks');
    } finally {
      first?.dispose();
      second?.dispose();
      try {
        await auth.signOut();
        _log('Probe signed out');
      } catch (_) {
        _log('WARNING: sign-out failed; sign out before reusing this origin.');
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('CYCLO — D5.5 Repository Probe')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text('Development only. Use an existing normal test account with a completed Firestore profile. Reads private datasets twice, tests denied queries, and makes no Firestore writes. No account IDs or voucher codes are printed.'),
              const SizedBox(height: 16),
              TextField(
                controller: _email,
                enabled: !_busy,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Test email'),
              ),
              TextField(
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Test password'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _run,
                child: Text(_busy ? 'Testing...' : 'Run repository test'),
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
