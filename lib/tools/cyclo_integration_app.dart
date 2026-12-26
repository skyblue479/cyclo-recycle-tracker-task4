// Phase E web integration entry point. Never initializes the live Firebase app.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../main.dart' show CycloApp;
import '../services/firebase_identity_service.dart';
import '../services/integration_session_factory.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (!kIsWeb || kReleaseMode) {
      throw StateError('E1 is a debug web-only integration entry point.');
    }
    final app = await Firebase.initializeApp(
      name: 'cyclo-e1-local',
      options: const FirebaseOptions(
        apiKey: 'demo-cyclo-e1-api-key',
        appId: '1:1234567890:web:0000000000000000000000',
        messagingSenderId: '1234567890',
        projectId: 'demo-cyclo-e1',
        authDomain: 'demo-cyclo-e1.firebaseapp.com',
      ),
    );
    final auth = FirebaseAuth.instanceFor(app: app);
    final db = FirebaseFirestore.instanceFor(app: app);
    await auth.useAuthEmulator('127.0.0.1', 9099);
    db.useFirestoreEmulator('127.0.0.1', 8089);
    // No persistent auth across browser reload for this isolated debug entry.
    await auth.setPersistence(Persistence.NONE);
    await auth.signOut();
    debugPrint('E1 EMULATOR ONLY: demo-cyclo-e1 / Auth 9099 / Firestore 8089');
    runApp(CycloApp(
      identityService: FirebaseIdentityService(auth: auth, firestore: db),
      integrationSessionFactory: emulatorSessionFactory(auth, db),
    ));
  } catch (error) {
    debugPrint('E1 startup blocked: ${error.runtimeType}');
    runApp(const MaterialApp(home: Scaffold(body: Center(
      child: Text('Local integration startup failed. Check emulator setup. No live fallback.'),
    )))));
  }
}
