import '../models/collection_point.dart';
import '../models/material_item.dart';
import '../models/voucher_item.dart';

/// Pure document mapping: no Firebase dependency, network or fallback data.
/// The caller supplies the Firestore document ID and data().
class FirestoreCatalogueMapper {
  const FirestoreCatalogueMapper._();

  static Never _invalid(String id, String field) =>
      throw FormatException('Invalid catalogue document $id: $field');

  static String _text(String id, Map<String, dynamic> data, String key,
      {bool allowEmpty = false}) {
    final value = data[key];
    if (value is! String || (!allowEmpty && value.trim().isEmpty)) {
      _invalid(id, key);
    }
    return value;
  }

  static bool _flag(String id, Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value is! bool) _invalid(id, key);
    return value;
  }

  static int _positiveInt(String id, Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value is! int || value <= 0) _invalid(id, key);
    return value;
  }

  static double? _number(String id, Map<String, dynamic> data, String key,
      {double min = 0, double? max}) {
    final value = data[key];
    if (value == null) return null;
    if (value is! num || !value.isFinite || value < min ||
        (max != null && value > max)) {
      _invalid(id, key);
    }
    return value.toDouble();
  }

  static void _checkId(String id) {
    if (id.trim().isEmpty || id.contains('/')) _invalid(id, 'document ID');
  }

  static MaterialItem material(String id, Map<String, dynamic> data) {
    _checkId(id);
    return MaterialItem(
      id: id,
      name: _text(id, data, 'name'),
      pointsPerKg: _positiveInt(id, data, 'points_per_kg'),
      isActive: _flag(id, data, 'is_active'),
      rmPerKg: _number(id, data, 'rm_per_kg'),
      co2KgPerKg: _number(id, data, 'co2_kg_per_kg'),
    );
  }

  static CollectionPoint centre(String id, Map<String, dynamic> data,
      Map<String, MaterialItem> materialsById) {
    _checkId(id);
    final active = _flag(id, data, 'is_active');
    final latitude = _number(id, data, 'latitude', min: -90, max: 90);
    final longitude = _number(id, data, 'longitude', min: -180, max: 180);
    if ((latitude == null) != (longitude == null)) {
      _invalid(id, 'coordinate pair');
    }
    final rawIds = data['accepted_material_ids'];
    if (rawIds is! List || rawIds.any((value) => value is! String)) {
      _invalid(id, 'accepted_material_ids');
    }
    final ids = rawIds.cast<String>();
    if (ids.toSet().length != ids.length) {
      _invalid(id, 'duplicate accepted material ID');
    }
    final accepted = <MaterialItem>[];
    for (final materialId in ids) {
      final item = materialsById[materialId];
      if (item == null || item.id != materialId) {
        _invalid(id, 'unknown material ID $materialId');
      }
      accepted.add(item);
    }
    if (active && !accepted.any((item) => item.isActive)) {
      _invalid(id, 'active centre requires an active material');
    }
    return CollectionPoint(
      id: id,
      name: _text(id, data, 'name'),
      address: _text(id, data, 'address'),
      hours: _text(id, data, 'operating_hours', allowEmpty: true),
      note: _text(id, data, 'note', allowEmpty: true),
      latitude: latitude,
      longitude: longitude,
      acceptedMaterials: List.unmodifiable(accepted.map((item) => item.name)),
      isActive: active,
    );
  }

  static VoucherItem voucher(String id, Map<String, dynamic> data) {
    _checkId(id);
    return VoucherItem(
      id: id,
      name: _text(id, data, 'name'),
      merchant: _text(id, data, 'merchant'),
      category: _text(id, data, 'category'),
      description: _text(id, data, 'description'),
      terms: _text(id, data, 'terms'),
      pointsCost: _positiveInt(id, data, 'points_cost'),
      isActive: _flag(id, data, 'is_active'),
    );
  }
}
