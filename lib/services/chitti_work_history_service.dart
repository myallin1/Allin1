import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Local-first history for work items Chitti or the Admin workspace is
/// handling. This is intentionally separate from chat history: a chat can be
/// cleared or summarized, while a work item must remain recoverable after a
/// crash or a phone restart.
class ChittiWorkItem {
  const ChittiWorkItem({
    required this.id,
    required this.title,
    required this.updatedAt,
    this.filePath = '',
    this.summary = '',
    this.stage = 'draft',
    this.appVariant = 'customer',
    this.resumeRoute = '',
    this.resumeArgs = const <String, dynamic>{},
    this.archived = false,
  });

  final String id;
  final String title;
  final DateTime updatedAt;
  final String filePath;
  final String summary;
  final String stage;
  final String appVariant;
  final String resumeRoute;
  final Map<String, dynamic> resumeArgs;
  final bool archived;

  ChittiWorkItem copyWith({
    String? title,
    DateTime? updatedAt,
    String? filePath,
    String? summary,
    String? stage,
    String? appVariant,
    String? resumeRoute,
    Map<String, dynamic>? resumeArgs,
    bool? archived,
  }) {
    return ChittiWorkItem(
      id: id,
      title: title ?? this.title,
      updatedAt: updatedAt ?? this.updatedAt,
      filePath: filePath ?? this.filePath,
      summary: summary ?? this.summary,
      stage: stage ?? this.stage,
      appVariant: appVariant ?? this.appVariant,
      resumeRoute: resumeRoute ?? this.resumeRoute,
      resumeArgs: resumeArgs ?? this.resumeArgs,
      archived: archived ?? this.archived,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
        'filePath': filePath,
        'summary': summary,
        'stage': stage,
        'appVariant': appVariant,
        'resumeRoute': resumeRoute,
        'resumeArgs': resumeArgs,
        'archived': archived,
      };

  factory ChittiWorkItem.fromJson(Map<String, dynamic> json) {
    final updatedMs = (json['updatedAt'] as num?)?.toInt() ?? 0;
    return ChittiWorkItem(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Untitled work',
      updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedMs),
      filePath: json['filePath']?.toString() ?? '',
      summary: json['summary']?.toString() ?? '',
      stage: json['stage']?.toString() ?? 'draft',
      appVariant: json['appVariant']?.toString() ?? 'customer',
      resumeRoute: json['resumeRoute']?.toString() ?? '',
      resumeArgs: json['resumeArgs'] is Map
          ? Map<String, dynamic>.from(json['resumeArgs'] as Map)
          : const <String, dynamic>{},
      archived: json['archived'] == true,
    );
  }
}

class ChittiWorkHistoryService {
  ChittiWorkHistoryService._();

  static final instance = ChittiWorkHistoryService._();
  static const _key = 'chitti_work_history_v1';

  Future<List<ChittiWorkItem>> list({bool includeArchived = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_key) ?? const <String>[];
    final items = <ChittiWorkItem>[];
    for (final encoded in raw) {
      try {
        final decoded = jsonDecode(encoded);
        if (decoded is! Map) continue;
        final item = ChittiWorkItem.fromJson(
          Map<String, dynamic>.from(decoded),
        );
        if (item.id.isEmpty || (!includeArchived && item.archived)) continue;
        items.add(item);
      } catch (_) {
        // One malformed history entry must not hide the remaining work.
      }
    }
    items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return items;
  }

  Future<ChittiWorkItem?> latest() async {
    final items = await list();
    return items.isEmpty ? null : items.first;
  }

  Future<void> save(ChittiWorkItem item) async {
    final items = await list(includeArchived: true);
    final next = item.copyWith(updatedAt: DateTime.now());
    final index = items.indexWhere((candidate) => candidate.id == item.id);
    if (index == -1) {
      items.add(next);
    } else {
      items[index] = next;
    }
    await _write(items);
  }

  Future<void> rename(String id, String title) async {
    final items = await list(includeArchived: true);
    final index = items.indexWhere((item) => item.id == id);
    if (index == -1) return;
    items[index] = items[index].copyWith(title: title.trim());
    await _write(items);
  }

  /// Archive instead of delete: the user's work remains recoverable.
  Future<void> archive(String id) async {
    final items = await list(includeArchived: true);
    final index = items.indexWhere((item) => item.id == id);
    if (index == -1) return;
    items[index] = items[index].copyWith(archived: true);
    await _write(items);
  }

  Future<void> restore(String id) async {
    final items = await list(includeArchived: true);
    final index = items.indexWhere((item) => item.id == id);
    if (index == -1) return;
    items[index] = items[index].copyWith(archived: false);
    await _write(items);
  }

  Future<void> _write(List<ChittiWorkItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded =
        items.map((item) => jsonEncode(item.toJson())).toList(growable: false);
    await prefs.setStringList(_key, encoded);
  }
}
