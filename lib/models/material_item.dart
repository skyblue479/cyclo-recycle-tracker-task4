class MaterialItem {
  final String id;
  final String name;
  final int pointsPerKg;
  final bool isActive;
  final double? rmPerKg;
  final double? co2KgPerKg;

  const MaterialItem({
    required this.id,
    required this.name,
    required this.pointsPerKg,
    this.isActive = true,
    this.rmPerKg,
    this.co2KgPerKg,
  });

  MaterialItem copyWith({
    String? id,
    String? name,
    int? pointsPerKg,
    bool? isActive,
    double? rmPerKg,
    double? co2KgPerKg,
  }) {
    return MaterialItem(
      id: id ?? this.id,
      name: name ?? this.name,
      pointsPerKg: pointsPerKg ?? this.pointsPerKg,
      isActive: isActive ?? this.isActive,
      rmPerKg: rmPerKg ?? this.rmPerKg,
      co2KgPerKg: co2KgPerKg ?? this.co2KgPerKg,
    );
  }
}
