import 'package:hive_flutter/hive_flutter.dart';

import 'chitti/chitti_memory_extractor.dart';

/// Bounded retrieval memory for shop-specific insights. It does not train or
/// mutate an AI model; it stores explicit observations for prompt retrieval.
class ChittiNeuralMemoryService {
  ChittiNeuralMemoryService._();
  static final ChittiNeuralMemoryService instance =
      ChittiNeuralMemoryService._();

  static const _boxName = 'chitti_neural_memory_v1';
  static const _maxInsightsPerTenant = 50;
  Box<dynamic>? _box;

  Future<Box<dynamic>> _open() async {
    if (_box != null && _box!.isOpen) return _box!;
    if (!Hive.isBoxOpen(_boxName)) await Hive.initFlutter();
    _box = await Hive.openBox<dynamic>(_boxName);
    return _box!;
  }

  Future<void> record({
    required String dimension,
    required String insight,
    String tenantId = 'default',
    double confidence = 0.6,
    DateTime? expiresAt,
  }) async {
    final value = insight.trim();
    final type = dimension.trim().toLowerCase();
    // Defense in depth: callers such as tool execution may write directly
    // without going through the extractor. Never persist credentials or
    // one-time secrets even through that lower-level API.
    if (value.isEmpty ||
        type.isEmpty ||
        value.length > 240 ||
        ChittiMemoryExtractor.containsSecret(value)) {
      return;
    }
    final box = await _open();
    final tenant = _cleanTenant(tenantId);
    final key = '$tenant:$type:${value.toLowerCase()}';
    final old = box.get(key);
    final now = DateTime.now().millisecondsSinceEpoch;
    await box.put(key, <String, dynamic>{
      'dimension': type,
      'tenantId': tenant,
      'insight': value,
      'confidence': confidence.clamp(0.0, 1.0),
      'count': (old is Map ? old['count'] as int? ?? 0 : 0) + 1,
      'updatedAt': now,
      if (expiresAt != null) 'expiresAt': expiresAt.toIso8601String(),
    });
    await _trim(box);
  }

  Future<String> buildMemoryPromptContext({
    String query = '',
    String tenantId = 'default',
  }) async {
    final box = await _open();
    final tenant = _cleanTenant(tenantId);
    final items = box.values
        .whereType<Map<dynamic, dynamic>>()
        .map(Map<String, dynamic>.from)
        .where((item) => item['tenantId'] == tenant)
        .where((item) {
          final rawExpiry = item['expiresAt'] as String?;
          final expiry = rawExpiry == null ? null : DateTime.tryParse(rawExpiry);
          return expiry == null || expiry.isAfter(DateTime.now());
        })
        .toList();
    final queryTokens = query
        .toLowerCase()
        .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
        .where((token) => token.length > 1)
        .toSet();
    items.sort((a, b) {
      final aText = '${a['dimension']} ${a['insight']}'.toLowerCase();
      final bText = '${b['dimension']} ${b['insight']}'.toLowerCase();
      final aMatch = queryTokens.where(aText.contains).length;
      final bMatch = queryTokens.where(bText.contains).length;
      final left = (a['confidence'] as num? ?? 0) * (a['count'] as num? ?? 1);
      final right = (b['confidence'] as num? ?? 0) * (b['count'] as num? ?? 1);
      return (bMatch * 100 + right).compareTo(aMatch * 100 + left);
    });
    if (items.isEmpty) return '';
    if (queryTokens.isNotEmpty) {
      final hasMatch = items.any((item) {
        final text = '${item['dimension']} ${item['insight']}'.toLowerCase();
        return queryTokens.any(text.contains);
      });
      if (!hasMatch) return '';
    }
    final lines = items
        .take(12)
        .map((item) => '- ${item['dimension']}: ${item['insight']}')
        .join('\n');
    return 'Saved shop insights; verify before relying on them:\n$lines';
  }

  Future<void> clear() async => (await _open()).clear();

  Future<void> _trim(Box<dynamic> box) async {
    final now = DateTime.now();
    final entriesByTenant = <String, List<MapEntry<dynamic, Map<String, dynamic>>>>{};
    for (final key in box.keys.toList()) {
      final raw = box.get(key);
      if (raw is Map) {
        final item = Map<String, dynamic>.from(raw);
        final rawExpiry = item['expiresAt'] as String?;
        final expiry = rawExpiry == null ? null : DateTime.tryParse(rawExpiry);
        if (expiry != null && !expiry.isAfter(now)) {
          await box.delete(key);
          continue;
        }
        final tenant = item['tenantId'] as String? ?? 'default';
        entriesByTenant.putIfAbsent(tenant, () => <MapEntry<dynamic, Map<String, dynamic>>>[])
            .add(MapEntry(key, item));
      }
    }
    for (final entries in entriesByTenant.values) {
      if (entries.length <= _maxInsightsPerTenant) continue;
      entries.sort(
        (a, b) => (a.value['updatedAt'] as int? ?? 0)
            .compareTo(b.value['updatedAt'] as int? ?? 0),
      );
      for (var i = 0; i < entries.length - _maxInsightsPerTenant; i++) {
        await box.delete(entries[i].key);
      }
    }
  }

  String _cleanTenant(String value) {
    final clean = value.trim();
    if (clean.isEmpty) return 'default';
    return clean.replaceAll(RegExp('[^a-zA-Z0-9_.-]'), '_');
  }
}
