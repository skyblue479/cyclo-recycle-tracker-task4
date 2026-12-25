import 'dart:convert';
import 'dart:io';

import 'package:cyclo_recycle_tracker/models/material_item.dart';
import 'package:cyclo_recycle_tracker/services/firestore_catalogue_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final seed = (jsonDecode(File('scripts/catalogue.json').readAsStringSync())
      as List).cast<Map<String, dynamic>>();
  final materials = <String, MaterialItem>{
    for (final row in seed.where((r) => r['collection'] == 'materials'))
      row['id'] as String: FirestoreCatalogueMapper.material(
        row['id'] as String, row['data'] as Map<String, dynamic>),
  };
  final material = seed.first['data'] as Map<String, dynamic>;
  final centre = seed.firstWhere((r) => r['collection'] == 'recycling_centres')
      ['data'] as Map<String, dynamic>;
  final voucher = seed.firstWhere((r) => r['collection'] == 'vouchers')
      ['data'] as Map<String, dynamic>;

  test('D2-01 maps all 18 seeded catalogue documents', () {
    expect(materials.length, 4);
    expect(materials['MAT-001']!.name, 'Plastic');
    expect(materials['MAT-001']!.pointsPerKg, 10);
    final centres = seed.where((r) => r['collection'] == 'recycling_centres')
        .map((r) => FirestoreCatalogueMapper.centre(r['id'] as String,
            r['data'] as Map<String, dynamic>, materials)).toList();
    expect(centres.length, 2);
    expect(centres.first.acceptedMaterials, ['Plastic', 'Paper', 'Glass', 'Metal']);
    final vouchers = seed.where((r) => r['collection'] == 'vouchers')
        .map((r) => FirestoreCatalogueMapper.voucher(r['id'] as String,
            r['data'] as Map<String, dynamic>)).toList();
    expect(vouchers.length, 12);
    expect(vouchers.first.pointsCost, 200);
  });

  test('D2-02 maps optional numeric material fields', () {
    final mapped = FirestoreCatalogueMapper.material('MAT-X',
        {...material, 'rm_per_kg': 2, 'co2_kg_per_kg': 0.5, 'is_active': false});
    expect(mapped.rmPerKg, 2.0);
    expect(mapped.co2KgPerKg, 0.5);
    expect(mapped.isActive, false);
  });

  test('D2-03 rejects invalid material rates', () {
    for (final bad in [0, -1, '10', 1.5, null]) {
      expect(() => FirestoreCatalogueMapper.material('MAT-X',
          {...material, 'points_per_kg': bad}), throwsFormatException);
    }
  });

  test('D2-04 rejects missing active flag', () {
    expect(() => FirestoreCatalogueMapper.material('MAT-X',
        Map<String, dynamic>.of(material)..remove('is_active')),
        throwsFormatException);
  });

  test('D2-05 rejects unknown material references', () {
    expect(() => FirestoreCatalogueMapper.centre('CTR-X',
        {...centre, 'accepted_material_ids': ['MAT-UNKNOWN']}, materials),
        throwsFormatException);
  });

  test('D2-06 rejects invalid coordinates', () {
    for (final pair in [[91, 100], [2, 181], [null, 100]]) {
      expect(() => FirestoreCatalogueMapper.centre('CTR-X',
          {...centre, 'latitude': pair[0], 'longitude': pair[1]}, materials),
          throwsFormatException);
    }
  });

  test('D2-07 preserves inactive centre and copyWith flag', () {
    final mapped = FirestoreCatalogueMapper.centre('CTR-X',
        {...centre, 'is_active': false}, materials);
    expect(mapped.isActive, false);
    expect(mapped.copyWith(name: 'Changed').isActive, false);
  });

  test('D2-08 rejects active centre without active materials', () {
    final inactive = {for (final item in materials.values)
        item.id: item.copyWith(isActive: false)};
    expect(() => FirestoreCatalogueMapper.centre('CTR-X', centre, inactive),
        throwsFormatException);
  });

  test('D2-09 rejects invalid voucher cost', () {
    expect(() => FirestoreCatalogueMapper.voucher('VCH-X',
        {...voucher, 'points_cost': -100}), throwsFormatException);
  });

  test('D2-10 rejects duplicate accepted material references', () {
    expect(() => FirestoreCatalogueMapper.centre('CTR-X',
        {...centre, 'accepted_material_ids': ['MAT-001', 'MAT-001']}, materials),
        throwsFormatException);
  });
}
