class CollectionPoint {
  final String id;
  final String name;
  final String address;
  final String hours;
  final String note;
  final double? latitude;
  final double? longitude;
  final List<String> acceptedMaterials;
  final bool isActive;

  const CollectionPoint({
    this.id = '',
    required this.name,
    required this.address,
    required this.hours,
    required this.note,
    this.latitude,
    this.longitude,
    this.isActive = true,
    this.acceptedMaterials = const ['Plastic', 'Paper', 'Glass', 'Metal'],
  });

  String get mapUrl {
    final query = latitude != null && longitude != null
        ? '$latitude,$longitude'
        : '$name $address';
    return 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(query)}';
  }

  CollectionPoint copyWith({
    String? id,
    String? name,
    String? address,
    String? hours,
    String? note,
    double? latitude,
    double? longitude,
    List<String>? acceptedMaterials,
    bool? isActive,
    bool clearCoordinates = false,
  }) {
    return CollectionPoint(
      id: id ?? this.id,
      name: name ?? this.name,
      address: address ?? this.address,
      hours: hours ?? this.hours,
      note: note ?? this.note,
      latitude: clearCoordinates ? null : latitude ?? this.latitude,
      longitude: clearCoordinates ? null : longitude ?? this.longitude,
      acceptedMaterials: acceptedMaterials ?? this.acceptedMaterials,
      isActive: isActive ?? this.isActive,
    );
  }
}
