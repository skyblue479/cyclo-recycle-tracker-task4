import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'firestore_cyclo_repository.dart';

typedef IntegrationSessionFactory = FirestoreCycloRepository Function(
  String uid, bool adminScope,
);

/// Explicit dependency injection: never fall back to a default Firebase app.
IntegrationSessionFactory emulatorSessionFactory(
  FirebaseAuth auth, FirebaseFirestore firestore,
) {
  if (auth.app.name != firestore.app.name ||
      auth.app.options.projectId != 'demo-cyclo-e1' ||
      firestore.app.options.projectId != 'demo-cyclo-e1') {
    throw StateError('Phase E requires the dedicated emulator app.');
  }
  return (uid, adminScope) {
    if (uid.isEmpty || auth.currentUser?.uid != uid) {
      throw StateError('Authenticated session changed.');
    }
    return FirestoreCycloRepository(
      auth: auth, firestore: firestore, adminScope: adminScope,
    );
  };
}
