import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// Small, user-controlled long-term memory for Chitti.
///
/// This is retrieval memory, not on-device model training. We store only
/// explicit facts/preferences, keep the data bounded, and inject only the
/// few entries relevant to the current question.
class ChittiPersistentMemoryService {
  ChittiPersistentMemoryService._();
  static final ChittiPersistentMemoryService instance =
      ChittiPersistentMemoryService._();

  static const String _boxName = 'chitti_persistent_memory_v1';
  static const int maxEntries = 100;
  static const int maxValueLength = 240;
  static const Duration defaultTtl = Duration(days: 180);

  Box<dynamic>? _box;

  Future<Box<dynamic>> _openBox() async {
    final current = _box;
    if (current != null && current.isOpen) return current;
    if (!Hive.isBoxOpen(_boxName)) await Hive.initFlutter();
    _box = await Hive.openBox<dynamic>(_boxName);
    return _box!;
  }

  /// Stores an explicit fact or preference. Callers should not pass secrets,
  /// passwords, payment data, health data, or raw conversation transcripts.
  Future<void> remember({
    required String category,
    required String value,
    String? source,
    Duration ttl = defaultTtl,
  }) async {
    final cleanCategory = category.trim().toLowerCase();
    final cleanValue = value.trim();
    if (cleanCategory.isEmpty || cleanValue.isEmpty) return;
    if (cleanValue.length > maxValueLength) return;

    final box = await _openBox();
    final id = _id(cleanCategory, cleanValue);
    final now = DateTime.now().millisecondsSinceEpoch;
    await box.put(id, <String, dynamic>{
      'id': id,
      'category': cleanCategory,
      'value': cleanValue,
      'source': source?.trim(),
      'createdAt': (box.get(id) as Map?)?['createdAt'] ?? now,
      'updatedAt': now,
      'expiresAt': now + ttl.inMilliseconds,
      'lastUsedAt': now,
    });
    await _prune(box);
  }

  Future<List<Map<String, dynamic>>> relevantTo(
    String query, {
    int limit = 5,
  }) async {
    final tokens = _tokens(query);
    if (tokens.isEmpty) return const <Map<String, dynamic>>[];
    final box = await _openBox();
    final now = DateTime.now().millisecondsSinceEpoch;
    final ranked = <({int score, Map<String, dynamic> item})>[];
    for (final raw in box.values) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      if ((item['expiresAt'] as int? ?? 0) <= now) continue;
      final haystack = '${item['category']} ${item['value']}'.toLowerCase();
      final score = tokens.where(haystack.contains).length;
      if (score > 0) ranked.add((score: score, item: item));
    }
    ranked.sort((a, b) => b.score.compareTo(a.score));
    final selected = ranked.take(limit.clamp(1, 20)).toList();
    for (final entry in selected) {
      await box.put(entry.item['id'], <String, dynamic>{
        ...entry.item,
        'lastUsedAt': now,
      });
    }
    return selected.map((entry) => entry.item).toList(growable: false);
  }

  Future<String> promptContext(String query) async {
    final items = await relevantTo(query);
    if (items.isEmpty) return '';
    return [
      'Relevant saved Chitti memory (use only if it helps):',
      ...items.map((item) => '- ${item['category']}: ${item['value']}'),
    ].join('\n');
  }

  Future<void> forgetCategory(String category) async {
    final box = await _openBox();
    final target = category.trim().toLowerCase();
    for (final key in box.keys.toList()) {
      final value = box.get(key);
      if (value is Map && value['category'] == target) await box.delete(key);
    }
  }

  Future<void> clear() async => (await _openBox()).clear();

  String _id(String category, String value) => sha256
      .convert(utf8.encode('$category\u0000${value.toLowerCase()}'))
      .toString();

  Set<String> _tokens(String text) => text
      .toLowerCase()
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((token) => token.length > 1)
      .toSet();

  Future<void> _prune(Box<dynamic> box) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final entries = <Map<String, dynamic>>[];
    for (final key in box.keys.toList()) {
      final raw = box.get(key);
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      if ((item['expiresAt'] as int? ?? 0) <= now) {
        await box.delete(key);
      } else {
        entries.add(item);
      }
    }
    entries.sort(
      (a, b) => (a['lastUsedAt'] as int? ?? 0)
          .compareTo(b['lastUsedAt'] as int? ?? 0),
    );
    final excess = entries.length - maxEntries;
    for (var i = 0; i < excess; i++) {
      await box.delete(entries[i]['id']);
    }
  }
}
