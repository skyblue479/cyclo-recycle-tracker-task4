// Development-only read probe. Run on a separate browser port.
// No profile or Firestore writes; never use real user credentials.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const MaterialApp(home: ConnectivityProbe()));
}

class ConnectivityProbe extends StatefulWidget {
  const ConnectivityProbe({super.key});

  @override
  State<ConnectivityProbe> createState() => _ConnectivityProbeState();
}

class _ConnectivityProbeState extends State<ConnectivityProbe> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _messages = <String>[];
  bool _busy = false;

  void _log(String message) {
    debugPrint(message);
    if (mounted) setState(() => _messages.add(message));
  }

  Future<void> _run() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) return;
    setState(() {
      _busy = true;
      _messages.clear();
    });
    _password.clear();
    final auth = FirebaseAuth.instance;
    final db = FirebaseFirestore.instance;
    const options = GetOptions(source: Source.server);
    try {
      _log('Project: ${Firebase.app().options.projectId}');
      if (Firebase.app().options.projectId != 'cyclo-database-5cc2d') {
        throw StateError('Unexpected Firebase project');
      }
      await auth.signOut();
      var anonymousDenied = false;
      try {
        await db.collection('materials').doc('MAT-001').get(options);
      } on FirebaseException catch (e) {
        if (e.code != 'permission-denied') rethrow;
        anonymousDenied = true;
        _log('PASS: anonymous catalogue read denied');
      }
      if (!anonymousDenied) {
        _log('FAIL: anonymous read unexpectedly allowed');
        return;
      }

      await auth.signInWithEmailAndPassword(email: email, password: password);
      _log('PASS: Firebase email/password sign-in');

      const expected = {
        'materials': 4,
        'recycling_centres': 2,
        'vouchers': 12,
      };
      var allPassed = true;
      for (final entry in expected.entries) {
        final snapshot = await db.collection(entry.key).get(options);
        final ok = snapshot.size == entry.value && !snapshot.metadata.isFromCache;
        allPassed = allPassed && ok;
        _log('${ok ? 'PASS' : 'CHECK'}: ${entry.key} = ${snapshot.size} documents (expected ${entry.value}; server read)');
      }
      final plastic = await db.collection('materials').doc('MAT-001').get(options);
      final data = plastic.data();
      final ok = data?['name'] == 'Plastic' && data?['points_per_kg'] == 10;
      allPassed = allPassed && ok;
      _log('${ok ? 'PASS' : 'CHECK'}: MAT-001 = ${data?['name']}, ${data?['points_per_kg']} pts/kg');
      _log(allPassed ? 'B9 catalogue probe PASSED' : 'B9 catalogue probe: review mismatches');
    } on FirebaseException catch (e) {
      _log('FAIL: ${e.plugin}/${e.code}');
    } catch (e) {
      _log('FAIL: ${e.runtimeType}');
    } finally {
      try {
        await auth.signOut();
        _log('Probe signed out');
      } catch (_) {
        _log('WARNING: sign-out failed; close the probe browser');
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
      appBar: AppBar(title: const Text('CYCLO — B9 Connectivity Probe')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.all(24),
            shrinkWrap: true,
            children: [
              const Text('Development-only. Use a dedicated Firebase test account. This signs out the current session and performs server reads only.'),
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
                child: Text(_busy ? 'Testing...' : 'Run connectivity test'),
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
