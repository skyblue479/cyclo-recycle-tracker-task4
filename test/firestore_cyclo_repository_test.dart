import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeCatalogueSource implements FirestoreCatalogueSource {
  FakeCatalogueSource(this.currentUid);

  @override
  String? currentUid;
  final changes = StreamController<String?>.broadcast(sync: true);
  final seed = (jsonDecode(File('scripts/catalogue.json').readAsStringSync())
      as List).cast<Map<String, dynamic>>();
  int reads = 0;
  Object? failure;
  Completer<void>? gate;

  @override
  Stream<String?> get uidChanges => changes.stream;

  void switchTo(String? uid) {
    currentUid = uid;
    changes.add(uid);
  }

  @override
  Future<List<CatalogueDocument>> readCollection(String collection) async {
    reads++;
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
    return seed.where((row) => row['collection'] == collection)
        .map((row) => CatalogueDocument(row['id'] as String,
            row['data'] as Map<String, dynamic>)).toList();
  }
}

void main() {
  late FakeCatalogueSource source;
  late FirestoreCycloRepository repo;

  setUp(() {
    source = FakeCatalogueSource('alice');
    repo = FirestoreCycloRepository.withSource(source);
  });

  tearDown(() async {
    repo.dispose();
    await source.changes.close();
  });

  test('D3-01 anonymous construction denied', () {
    source.switchTo(null);
    expect(() => FirestoreCycloRepository.withSource(source), throwsStateError);
  });

  test('D3-02 no demo data before successful load', () {
    expect(repo.sessionUid, 'alice');
    expect(repo.sessionActive, true);
    expect(repo.isLoaded, false);
    expect(repo.materials, isEmpty);
    expect(repo.centres, isEmpty);
    expect(repo.vouchers, isEmpty);
    expect(repo.records, isEmpty);
  });

  test('D3-03 loading state and complete catalogue published', () async {
    final states = <String>[];
    repo.addListener(() {
      states.add('${repo.isLoading}:${repo.isLoaded}');
    });
    await repo.refreshCatalogue();
    expect(states, ['true:false', 'false:true']);
    expect(repo.materials.length, 4);
    expect(repo.centres.length, 2);
    expect(repo.vouchers.length, 12);
    expect(repo.materialRates['Plastic'], 10);
    expect(repo.materialByName('Plastic')!.id, 'MAT-001');
    expect(repo.loadError, isNull);
  });

  test('D3-04 concurrent loads share one read cycle', () async {
    final first = repo.refreshCatalogue();
    final second = repo.refreshCatalogue();
    expect(identical(first, second), true);
    await Future.wait([first, second]);
    expect(source.reads, 3);
  });

  test('D3-05 account switch invalidates previously loaded cache', () async {
    await repo.refreshCatalogue();
    source.switchTo('bob');
    expect(repo.sessionActive, false);
    expect(repo.isLoaded, false);
    expect(repo.materials, isEmpty);
    expect(repo.centres, isEmpty);
    expect(repo.vouchers, isEmpty);
    expect(() => repo.refreshCatalogue(), throwsStateError);
    source.switchTo('alice');
    expect(repo.sessionActive, false);
  });

  test('D3-06 in-flight response cannot restore invalidated cache', () async {
    source.gate = Completer<void>();
    final pending = repo.refreshCatalogue();
    final rejected = expectLater(pending, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    expect(source.reads, 3);
    source.switchTo(null);
    source.gate!.complete();
    await rejected;
    expect(repo.materials, isEmpty);
    expect(repo.isLoading, false);
    expect(repo.isLoaded, false);
  });

  test('D3-07 failed refresh clears old data and exposes error', () async {
    await repo.refreshCatalogue();
    source.failure = StateError('Unavailable');
    await expectLater(repo.refreshCatalogue(), throwsStateError);
    expect(repo.materials, isEmpty);
    expect(repo.centres, isEmpty);
    expect(repo.vouchers, isEmpty);
    expect(repo.loadError, same(source.failure));
    expect(repo.isLoaded, false);
    expect(repo.isLoading, false);
    source.failure = null;
    await repo.refreshCatalogue();
    expect(repo.isLoaded, true);
    expect(repo.loadError, isNull);
  });

  test('D3-08 unsupported reads and mutations cannot use demo fallback', () async {
    await expectLater(repo.fetchRecords(), throwsUnsupportedError);
    await expectLater(repo.fetchUsers(), throwsUnsupportedError);
    await expectLater(repo.deleteMaterial('MAT-001'), throwsUnsupportedError);
    await expectLater(repo.createSubmission(
      userId: 'alice', userName: 'Alice', material: 'Plastic',
      weight: 1, estimatedPoints: 10, collectionPoint: 'Centre',
      evidence: [1],
    ), throwsUnsupportedError);
    expect(() => repo.authenticateAdmin('admin', 'admin123'),
        throwsUnsupportedError);
    expect(source.reads, 0);
  });

  test('D3-09 explicit invalidation cannot be reversed', () async {
    await repo.refreshCatalogue();
    repo.invalidateSession();
    expect(repo.sessionActive, false);
    expect(repo.materialRates, isEmpty);
    expect(repo.loadError, isNull);
    expect(() => repo.refreshCatalogue(), throwsStateError);
  });

  test('D3-10 published catalogue lists cannot be mutated', () async {
    await repo.refreshCatalogue();
    expect(() => repo.materials.clear(), throwsUnsupportedError);
    expect(() => repo.centres.clear(), throwsUnsupportedError);
    expect(() => repo.vouchers.clear(), throwsUnsupportedError);
    expect(repo.materials.length, 4);
  });
}
