class ScannedProduct {
  final String barcode;
  final String name;
  final String? brand;
  final String category;
  final String? imageUrl;
  final String defaultStorageLocation;

  const ScannedProduct({
    required this.barcode,
    required this.name,
    this.brand,
    required this.category,
    this.imageUrl,
    required this.defaultStorageLocation,
  });

  Map<String, dynamic> toMap() {
    return {
      'barcode': barcode,
      'name': name,
      if (brand != null && brand!.isNotEmpty) 'brand': brand,
      'category': category,
      if (imageUrl != null && imageUrl!.isNotEmpty) 'imageUrl': imageUrl,
      'defaultStorageLocation': defaultStorageLocation,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScannedProduct &&
          runtimeType == other.runtimeType &&
          barcode == other.barcode &&
          name == other.name &&
          brand == other.brand &&
          category == other.category &&
          imageUrl == other.imageUrl &&
          defaultStorageLocation == other.defaultStorageLocation;

  @override
  int get hashCode => Object.hash(
    barcode,
    name,
    brand,
    category,
    imageUrl,
    defaultStorageLocation,
  );

  @override
  String toString() =>
      'ScannedProduct(barcode: $barcode, name: $name, brand: $brand, category: $category, defaultStorageLocation: $defaultStorageLocation, imageUrl: $imageUrl)';
}
