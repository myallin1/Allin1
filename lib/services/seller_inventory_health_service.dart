/// Derives a seller-facing stock health summary from existing product maps.
/// It never writes inventory or assumes a new Firestore schema.
class SellerInventoryHealthSummary {
  const SellerInventoryHealthSummary({
    required this.total,
    required this.healthy,
    required this.lowStock,
    required this.unavailable,
  });

  final int total;
  final int healthy;
  final int lowStock;
  final int unavailable;

  bool get needsAttention => lowStock > 0 || unavailable > 0;
}

class SellerInventoryHealthService {
  SellerInventoryHealthService._();

  static SellerInventoryHealthSummary summarize(
    Iterable<Map<String, dynamic>> products,
  ) {
    var healthy = 0;
    var lowStock = 0;
    var unavailable = 0;
    var total = 0;

    for (final product in products) {
      total++;
      final available = product['inStock'] as bool? ??
          product['isAvailable'] as bool? ??
          true;
      final numericStock = (product['stockQuantity'] as num?)?.toInt() ??
          (product['stockCount'] as num?)?.toInt();
      if (!available || numericStock == 0) {
        unavailable++;
      } else if (numericStock != null && numericStock <= 5) {
        lowStock++;
      } else {
        healthy++;
      }
    }

    return SellerInventoryHealthSummary(
      total: total,
      healthy: healthy,
      lowStock: lowStock,
      unavailable: unavailable,
    );
  }
}
