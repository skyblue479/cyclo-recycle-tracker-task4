// D6.4 development probe: live admin repository reads, no database writes.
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
  runApp(const MaterialApp(home: AdminRepositoryProbe()));
}

class AdminRepositoryProbe extends StatefulWidget {
  const AdminRepositoryProbe({super.key});

  @override
  State<AdminRepositoryProbe> createState() => _AdminRepositoryProbeState();
}

class _AdminRepositoryProbeState extends State<AdminRepositoryProbe> {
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
    if (!condition) throw StateError('D6.4 assertion failed.');
    _passed++;
  }

  Future<void> _run({required bool expectAdmin}) async {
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
      _check(!role.metadata.isFromCache && !role.metadata.hasPendingWrites &&
          (role.data()?['is_active'] == true) == expectAdmin,
          'D6.4-01 Account matches expected role');

      final repo = FirestoreCycloRepository(adminScope: true);
      first = repo;
      _check(!repo.isAdminAuthorized && repo.adminDirectory == null &&
          repo.users.isEmpty && repo.admins.isEmpty && repo.records.isEmpty &&
          repo.systemNotifications.isEmpty && repo.dashboardMetrics == null,
          'D6.4-02 Requested scope grants no initial privileges');

      if (!expectAdmin) {
        var rejected = false;
        try {
          await repo.refreshAdminDirectory();
        } on StateError {
          rejected = true;
        }
        _check(rejected && !repo.isAdminAuthorized && !repo.sessionActive &&
            repo.adminDirectory == null,
            'D6.4-03 Normal account cannot establish admin scope');
        for (final name in ['users', 'admins', 'records', 'notifications']) {
          var denied = false;
          try {
            await db.collection(name).limit(1).get(options);
          } on FirebaseException catch (error) {
            if (error.code != 'permission-denied') rethrow;
            denied = true;
          }
          if (!denied) throw StateError('Unscoped query unexpectedly allowed: $name');
        }
        _check(true, 'D6.4-04 Firestore denies four privileged queries');
        _log('D6.4 NORMAL USER SUMMARY: $_passed/4 checks passed');
        return;
      }

      await repo.verifyAdminSession();
      _check(repo.isAdminAuthorized, 'D6.4-03 Active server role verified');
      await repo.refreshAdminDirectory();
      _check(repo.isAdminDirectoryLoaded && repo.adminDirectoryError == null &&
          repo.adminDirectory!.admins.any((item) => item.uid == uid && item.isActive),
          'D6.4-04 Admin directory loaded and current role present');
      _check(repo.users.isNotEmpty && repo.users.every((item) =>
          item.uid != null && item.password.isEmpty) &&
          repo.admins.isNotEmpty && repo.admins.every((item) => item.password.isEmpty),
          'D6.4-05 Password-free directory: ${repo.users.length} users, ${repo.admins.length} admins');
      _check(repo.records.length == repo.adminDirectory!.records.length &&
          repo.adminDirectory!.records.every((r) => r.userId.isNotEmpty),
          'D6.4-06 Non-deleted submissions retrieved: ${repo.records.length}');
      final metrics = repo.dashboardMetrics!;
      final credited = repo.records.where((r) => r.isApproved && r.pointsCredited);
      _check(metrics.totalSubmissions == repo.records.length &&
          metrics.pending + metrics.approved + metrics.rejected == metrics.totalSubmissions &&
          metrics.approved == credited.length &&
          metrics.pointsCredited == credited.fold<int>(0, (n,r) => n + r.effectivePoints) &&
          (metrics.verifiedWeight - credited.fold<double>(0, (n,r) => n + r.effectiveWeight)).abs() < 0.000001,
          'D6.4-07 Dashboard metrics consistent with loaded records');
      await repo.refreshSystemNotifications();
      _check(repo.isSystemNotificationsLoaded && repo.systemNotificationsError == null &&
          repo.inbox.isEmpty && repo.systemNotifications.every((n) => !n.isRead),
          'D6.4-08 System notifications retrieved: ${repo.systemNotifications.length}');
      await repo.refreshCatalogue();
      _check(repo.isLoaded && repo.materials.isNotEmpty && repo.centres.isNotEmpty &&
          repo.vouchers.isNotEmpty, 'D6.4-09 Admin catalogue loaded');

      await auth.signOut();
      _check(!repo.isAdminAuthorized && repo.adminDirectory == null &&
          repo.dashboardMetrics == null && repo.users.isEmpty &&
          repo.admins.isEmpty && repo.records.isEmpty && repo.notifications.isEmpty,
          'D6.4-10 Logout hides privileged data');
      repo.invalidateSession();
      await auth.signInWithEmailAndPassword(email: email, password: password);
      _check(!repo.sessionActive && !repo.isAdminAuthorized && repo.adminDirectory == null,
          'D6.4-11 Invalidated repository remains unusable');
      final fresh = FirestoreCycloRepository(adminScope: true);
      second = fresh;
      await fresh.refreshAdminDirectory();
      await fresh.refreshSystemNotifications();
      _check(fresh.isAdminAuthorized && fresh.isAdminDirectoryLoaded &&
          fresh.isSystemNotificationsLoaded && fresh.dashboardMetrics != null,
          'D6.4-12 Fresh admin repository reloads privileged datasets');
      _log('D6.4 ADMIN SUMMARY: $_passed/12 checks passed');
      if (fresh.records.isEmpty || fresh.systemNotifications.isEmpty) {
        _log('NOTE: Empty datasets verify query access, not populated document mapping.');
      }
    } on FirebaseException catch (error) {
          if (error.code != 'permission-denied') rethrow;
          denied = true;
        }
        if (!denied) throw StateError('Unscoped query unexpectedly allowed: $name');
      }
      _check(true, 'D6.4-09 Firestore denies all four unscoped private queries');

      await auth.signOut();
      _check(!repo.sessionActive && repo.currentProfile == null &&
          repo.wallet == null && repo.records.isEmpty &&
          repo.notifications.isEmpty && repo.redemptions.isEmpty,
          'D6.4-10 Sign-out hides all private caches');
      repo.invalidateSession();
      await auth.signInWithEmailAndPassword(email: email, password: password);
      _check(!repo.sessionActive && repo.currentProfile == null &&
          repo.history.isEmpty && repo.inbox.isEmpty && repo.redemptions.isEmpty,
          'D6.4-11 Invalidated repository cannot be reused after re-login');

      final fresh = FirestoreCycloRepository();
      second = fresh;
      await fresh.refreshOwnProfile();
      await fresh.refreshOwnHistory();
      await fresh.refreshOwnNotifications();
      await fresh.refreshOwnRedemptions();
      _check(fresh.currentProfile?.uid == uid && fresh.isHistoryLoaded &&
          fresh.isInboxLoaded && fresh.isRedemptionLoaded,
          'D6.4-12 Fresh repository reloads all private datasets');
      _log('D6.4 SUMMARY: $_passed/12 checks passed');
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
      appBar: AppBar(title: const Text('CYCLO — D6.4 Repository Probe')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text('Development only. Run once with the existing active admin test account and once with the normal test account. No Firestore writes. Only counts and check results are printed.'),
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
                onPressed: _busy ? null : () => _run(expectAdmin: true),
                child: Text(_busy ? 'Testing...' : 'Run admin test'),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: _busy ? null : () => _run(expectAdmin: false),
                child: const Text('Run normal user denial test'),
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
