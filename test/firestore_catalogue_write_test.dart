import 'package:cyclo_recycle_tracker/models/collection_point.dart';
import 'package:cyclo_recycle_tracker/models/material_item.dart';
import 'package:cyclo_recycle_tracker/services/firestore_catalogue_source.dart';
import 'package:cyclo_recycle_tracker/services/firestore_cyclo_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'firestore_admin_scope_test.dart' show FakeRoleSource;
import 'firestore_cyclo_repository_test.dart' show FakeCatalogueSource;

class FakeCatalogueWriter extends FakeRoleSource implements FirestoreCatalogueWriter {
  final seed = FakeCatalogueSource('admin-uid').seed
      .map((row) => Map<String,dynamic>.from(row)).toList();
  int writes = 0;
  Object? writeFailure;
  bool failReadAfterWrite = false;
  bool readFailed = false;

  @override
  Future<List<CatalogueDocument>> readCollection(String collection) async {
    if (readFailed) throw StateError('Readback unavailable.');
    return seed.where((row) => row['collection'] == collection)
        .map((row) => CatalogueDocument(row['id'] as String,
          Map<String,dynamic>.from(row['data'] as Map))).toList();
  }

  @override
  Future<void> writeCatalogueItem(String uid, String collection, String id,
      CatalogueMutation mutation, Map<String,dynamic> fields) async {
    if (uid != currentUid || !active) throw StateError('Admin denied.');
    if (writeFailure != null) throw writeFailure!;
    final index = seed.indexWhere((row) => row['collection'] == collection && row['id'] == id);
    if (mutation == CatalogueMutation.create) {
      if (index >= 0) throw StateError('Document exists.');
      seed.add({'collection':collection,'id':id,'data':Map<String,dynamic>.from(fields)});
    } else {
      if (index < 0) throw StateError('Missing document.');
      final previous = Map<String,dynamic>.from(seed[index]['data'] as Map);
      seed[index]['data'] = {
        ...previous,
        if (mutation == CatalogueMutation.update) ...fields,
        if (mutation == CatalogueMutation.deactivate) 'is_active': false,
      };
    }
    writes++;
    if (failReadAfterWrite) readFailed = true;
  }
}

void main() {
  late FakeCatalogueWriter source;
  late FirestoreCycloRepository repo;
  const newMaterial = MaterialItem(id:'MAT-NEW',name:'Cardboard',pointsPerKg:12);
  const newCentre = CollectionPoint(name:'New centre',address:'Test address',
      hours:'9am to 5pm',note:'',acceptedMaterials:['Plastic']);
  setUp(() {
    source = FakeCatalogueWriter();
    repo = FirestoreCycloRepository.withSource(source, adminScope:true);
  });
  tearDown(() async {
    repo.dispose();
    await source.roles.close();
    await source.uids.close();
  });

  test('D7.2-01 creates material and refreshes catalogue', () async {
    await repo.createMaterial(newMaterial);
    expect(source.writes,1);
    expect(repo.materialByName('Cardboard')!.id,'MAT-NEW');
  });

  test('D7.2-02 update retains stable ID and existing numeric metadata', () async {
    await repo.createMaterial(newMaterial.copyWith(rmPerKg:2.0));
    await repo.updateMaterial(newMaterial.copyWith(name:'Cardboard sheets',pointsPerKg:20));
    final item = repo.materialByName('Cardboard sheets')!;
    expect(item.id,'MAT-NEW');
    expect(item.pointsPerKg,20);
    expect(item.rmPerKg,2.0);
  });

  test('D7.2-03 soft deactivation preserves historical catalogue entry', () async {
    await repo.createMaterial(newMaterial);
    await repo.deleteMaterial('MAT-NEW');
    expect(repo.materials.singleWhere((m)=>m.id=='MAT-NEW').isActive,false);
    expect(repo.materialByName('Cardboard'),isNull);
    await repo.updateMaterial(newMaterial.copyWith(pointsPerKg:15));
    expect(repo.materials.singleWhere((m)=>m.id=='MAT-NEW').isActive,false);
  });

  test('D7.2-04 centre creation generates stable ID and maps accepted names to IDs', () async {
    await repo.createCentre(newCentre);
    final centre = repo.centres.singleWhere((c)=>c.name=='New centre');
    expect(centre.id,startsWith('CTR-'));
    final saved = source.seed.singleWhere((row)=>row['id']==centre.id);
    expect(saved['data']['accepted_material_ids'],['MAT-001']);
  });

  test('D7.2-05 centre update and deactivation retain ID and references', () async {
    await repo.createCentre(newCentre);
    final centre = repo.centres.singleWhere((c)=>c.name=='New centre');
    await repo.updateCentre(centre.copyWith(address:'Changed',latitude:3.1,longitude:101.6));
    await repo.deleteCentre(centre.id);
    final saved=repo.centres.singleWhere((c)=>c.id==centre.id);
    expect(saved.address,'Changed');
    expect(saved.latitude,3.1);
    expect(saved.isActive,false);
    expect(saved.acceptedMaterials,['Plastic']);
  });

  test('D7.2-06 duplicate material name rejected case insensitively', () async {
    await expectLater(repo.createMaterial(newMaterial.copyWith(name:' plastic ')),throwsStateError);
    expect(source.writes,0);
  });

  test('D7.2-07 invalid rates and coordinates rejected before write', () async {
    await expectLater(repo.createMaterial(newMaterial.copyWith(pointsPerKg:0)),throwsArgumentError);
    await expectLater(repo.createCentre(newCentre.copyWith(latitude:91,longitude:100)),throwsArgumentError);
    expect(source.writes,0);
  });

  test('D7.2-08 unknown and duplicate centre references rejected', () async {
    await expectLater(repo.createCentre(newCentre.copyWith(acceptedMaterials:['Unknown'])),throwsStateError);
    await expectLater(repo.createCentre(newCentre.copyWith(acceptedMaterials:['Plastic','plastic'])),throwsArgumentError);
    expect(source.writes,0);
  });

  test('D7.2-09 cannot deactivate last active material of an active centre', () async {
    await repo.createCentre(newCentre);
    await expectLater(repo.deleteMaterial('MAT-001'),throwsStateError);
    expect(repo.materialByName('Plastic'),isNotNull);
    final centre=repo.centres.singleWhere((c)=>c.name=='New centre');
    await repo.deleteCentre(centre.id);
    await repo.deleteMaterial('MAT-001');
    expect(repo.materialByName('Plastic'),isNull);
  });

  test('D7.2-10 normal scope and inactive admin cannot write', () async {
    final normal=FirestoreCycloRepository.withSource(source);
    try {
      await expectLater(normal.createMaterial(newMaterial),throwsUnsupportedError);
    } finally { normal.dispose(); }
    source.active=false;
    await expectLater(repo.createMaterial(newMaterial),throwsStateError);
    expect(source.writes,0);
  });

  test('D7.2-11 duplicate ID cannot overwrite document on create', () async {
    await repo.createMaterial(newMaterial);
    await expectLater(repo.createMaterial(newMaterial.copyWith(name:'Another')),throwsStateError);
    expect(source.writes,1);
    expect(repo.materialByName('Cardboard'),isNotNull);
  });

  test('D7.2-12 committed write not reported failed if readback fails', () async {
    source.failReadAfterWrite=true;
    await repo.createMaterial(newMaterial);
    expect(source.writes,1);
    expect(repo.isLoaded,false);
    expect(repo.loadError,isA<StateError>());
    source.readFailed=false;
    await repo.refreshCatalogue();
    expect(repo.materialByName('Cardboard'),isNotNull);
  });

  test('D7.2-13 serialized writes recover after failure', () async {
    source.writeFailure=StateError('Denied');
    await expectLater(repo.createMaterial(newMaterial),throwsStateError);
    source.writeFailure=null;
    await repo.createMaterial(newMaterial);
    expect(source.writes,1);
  });
}
