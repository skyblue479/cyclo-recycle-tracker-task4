// D4 development probe: live Firestore repository reads, no database writes.
// Run on a separate web origin and use a dedicated test account.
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
  runApp(const MaterialApp(home: CatalogueRepositoryProbe()));
}

class CatalogueRepositoryProbe extends StatefulWidget {
  const CatalogueRepositoryProbe({super.key});

  @override
  State<CatalogueRepositoryProbe> createState() => _CatalogueRepositoryProbeState();
}

class _CatalogueRepositoryProbeState extends State<CatalogueRepositoryProbe> {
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
    if (!condition) throw StateError('D4 assertion failed.');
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
      var denied = false;
      try {
        final unexpected = FirestoreCycloRepository();
        unexpected.dispose();
      } on StateError {
        denied = true;
      }
      _check(denied, 'D4-01 Anonymous repository construction denied');

      await auth.signInWithEmailAndPassword(email: email, password: password);
      final repo = FirestoreCycloRepository();
      first = repo;
      _check(repo.sessionActive && !repo.isLoaded &&
          repo.materials.isEmpty && repo.centres.isEmpty && repo.vouchers.isEmpty,
          'D4-02 Authenticated repository starts without demo data');

      await repo.refreshCatalogue();
      _check(repo.isLoaded && !repo.isLoading && repo.loadError == null,
          'D4-03 Server-backed catalogue loaded');
      _check(repo.materials.length == 4,
          'D4-04 Materials: ${repo.materials.length} (seed baseline 4)');
      _check(repo.centres.length == 2,
          'D4-05 Centres: ${repo.centres.length} (seed baseline 2)');
      _check(repo.vouchers.length == 12,
          'D4-06 Vouchers: ${repo.vouchers.length} (seed baseline 12)');
      final plastic = repo.materialByName('Plastic');
      _check(plastic?.id == 'MAT-001' && plastic?.pointsPerKg == 10 &&
          repo.materialRates['Plastic'] == 10,
          'D4-07 MAT-001 Plastic mapped to 10 points/kg');
      final centre = repo.centres.firstWhere((item) => item.id == 'CTR-001');
      _check(centre.isActive &&
          centre.acceptedMaterials.toSet().containsAll(['Plastic', 'Paper', 'Glass', 'Metal']) &&
          centre.acceptedMaterials.length == 4,
          'D4-08 Centre references resolved to material names');
      final voucher = repo.vouchers.firstWhere((item) => item.id == 'VCH-001');
      _check(voucher.isActive && voucher.pointsCost == 200,
          'D4-09 VCH-001 mapped to 200 points');

      // Wait for the auth stream as well as checking immediate getter isolation.
      await auth.signOut();
      _check(!repo.sessionActive && repo.materials.isEmpty &&
          repo.centres.isEmpty && repo.vouchers.isEmpty,
          'D4-10 Sign-out hides all old catalogue caches');
      // Explicit route/session invalidation is also required in app integration.
      repo.invalidateSession();
      await auth.signInWithEmailAndPassword(email: email, password: password);
      _check(!repo.sessionActive && repo.materials.isEmpty,
          'D4-11 Invalidated repository stays unusable after re-login');
      final fresh = FirestoreCycloRepository();
      second = fresh;
      await fresh.refreshCatalogue();
      _check(fresh.sessionActive && fresh.isLoaded &&
          fresh.materials.length == 4 && fresh.centres.length == 2 &&
          fresh.vouchers.length == 12,
          'D4-12 Fresh repository retrieves persistent catalogue again');
      _log('D4 SUMMARY: $_passed/12 checks passed');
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
      appBar: AppBar(title: const Text('CYCLO — D4 Repository Probe')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text('Development only. Use an existing dedicated test account. The probe signs in and out, reads the live catalogue twice, and makes no Firestore writes. Expected values match the original seed baseline.'),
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
