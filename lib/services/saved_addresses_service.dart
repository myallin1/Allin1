import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// A delivery address the customer chose to keep (Home / Work / ...).
class SavedAddress {
  const SavedAddress({required this.label, required this.address, this.lat, this.lng});

  final String label;
  final String address;
  final double? lat;
  final double? lng;

  bool get hasCoords => lat != null && lng != null;

  Map<String, dynamic> toMap() => {'label': label, 'address': address, 'lat': lat, 'lng': lng};

  static SavedAddress? fromMap(Map<dynamic, dynamic> m) {
    final address = (m['address'] as String?)?.trim() ?? '';
    if (address.isEmpty) return null;
    return SavedAddress(
      label: (m['label'] as String?)?.trim().isNotEmpty ?? false ? m['label'] as String : 'Saved',
      address: address,
      lat: (m['lat'] as num?)?.toDouble(),
      lng: (m['lng'] as num?)?.toDouble(),
    );
  }
}

/// The customer's saved delivery addresses, kept ON THE DEVICE (Hive), per
/// AGENTS.md §13 local-first: no Firestore reads/writes, so saving or
/// picking an address costs nothing against the Spark quota. Same lazy
/// Hive self-init pattern as RecentPlacesService.
///
/// Exposed as a ValueNotifier so every open LocationCaptureField updates
/// the moment an address is saved or removed anywhere.
class SavedAddressesService {
  SavedAddressesService._();
  static final SavedAddressesService instance = SavedAddressesService._();

  static const _boxName = 'saved_addresses';
  static const _itemsKey = 'items';
  static const maxItems = 10;

  final ValueNotifier<List<SavedAddress>> addresses = ValueNotifier(const []);
  bool _loaded = false;

  Future<Box<dynamic>> _box() async {
    if (Hive.isBoxOpen(_boxName)) return Hive.box<dynamic>(_boxName);
    await Hive.initFlutter();
    return Hive.openBox<dynamic>(_boxName);
  }

  Future<void> load() async {
    if (_loaded) return;
    try {
      final raw = (await _box()).get(_itemsKey);
      if (raw is List) {
        addresses.value = raw.whereType<Map<dynamic, dynamic>>().map(SavedAddress.fromMap).whereType<SavedAddress>().toList();
      }
      _loaded = true;
    } catch (e) {
      debugPrint('[SavedAddressesService] read error: $e');
    }
  }

  Future<void> _persist(List<SavedAddress> list) async {
    addresses.value = list;
    try {
      await (await _box()).put(_itemsKey, list.map((a) => a.toMap()).toList());
    } catch (e) {
      debugPrint('[SavedAddressesService] write error: $e');
    }
  }

  /// Saving an address that is already saved (same text) replaces it, so
  /// re-saving updates its label/pin instead of creating a duplicate.
  Future<void> save(SavedAddress address) async {
    await load();
    final list = addresses.value
        .where((a) => a.address.trim().toLowerCase() != address.address.trim().toLowerCase())
        .toList()
      ..insert(0, address);
    await _persist(list.take(maxItems).toList());
  }

  Future<void> remove(SavedAddress address) async {
    await load();
    await _persist(addresses.value.where((a) => a.address != address.address).toList());
  }
}
