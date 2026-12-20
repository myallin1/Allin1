import 'package:hive_flutter/hive_flutter.dart';

import '../../config/app_knowledge.dart';

/// Compact runtime knowledge graph for Chitti.
///
/// This is retrieval memory, not local model training. The model remains the
/// planner; this graph supplies the relevant app nodes and their relationships
/// before a turn is sent to the model. The large graphify export is deliberately
/// not loaded on a phone.
class ChittiKnowledgeGraphService {
  ChittiKnowledgeGraphService._();
  static final ChittiKnowledgeGraphService instance =
      ChittiKnowledgeGraphService._();

  static const _boxName = 'chitti_knowledge_graph_v1';
  static const _maxEpisodes = 120;
  Box<dynamic>? _box;
  Future<Box<dynamic>>? _opening;

  Future<Box<dynamic>> _open() async {
    if (_box != null && _box!.isOpen) return _box!;
    final opening = _opening;
    if (opening != null) return opening;
    final future = () async {
      if (_box != null && _box!.isOpen) return _box!;
      if (!Hive.isBoxOpen(_boxName)) await Hive.initFlutter();
      _box = Hive.isBoxOpen(_boxName)
          ? Hive.box<dynamic>(_boxName)
          : await Hive.openBox<dynamic>(_boxName);
      return _box!;
    }();
    _opening = future;
    try {
      return await future;
    } finally {
      if (identical(_opening, future)) _opening = null;
    }
  }

  /// Returns a small, ranked neighbourhood for [query].
  Future<String> promptContext(String query, {int limit = 8}) async {
    final tokens = _expandedTokens(query);
    if (tokens.isEmpty) return '';
    final nodes = <_GraphNode>[];
    nodes.addAll(_staticNodes());
    final box = await _open();
    for (final raw in box.values) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      nodes.add(
        _GraphNode(
          id: item['id'] as String? ?? '',
          type: item['type'] as String? ?? 'memory',
          label: item['label'] as String? ?? '',
          description: item['description'] as String? ?? '',
          links: (item['links'] as List?)?.whereType<String>().toList() ??
              const <String>[],
        ),
      );
    }
    final ranked = nodes
        .map((node) => (node: node, score: node.score(tokens)))
        .where((entry) => entry.score > 0)
        .toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    if (ranked.isEmpty) return '';

    final selected = ranked.take(limit.clamp(1, 12)).toList();
    final selectedIds = selected.map((entry) => entry.node.id).toSet();
    // Add one-hop neighbours, but keep the prompt bounded.
    for (final entry in ranked) {
      if (selectedIds.contains(entry.node.id)) continue;
      final linked = selected.any(
        (item) =>
            item.node.links.contains(entry.node.id) ||
            entry.node.links.contains(item.node.id),
      );
      if (linked) {
        selected.add(entry);
        if (selected.length >= 12) break;
      }
    }
    return <String>[
      'Relevant Chitti knowledge graph (retrieval only; verify before acting):',
      ...selected.map(
        (entry) => '- ${entry.node.type}: ${entry.node.label} — '
            '${entry.node.description}',
      ),
    ].join('\n');
  }

  /// Stores a short, explicit episodic link for future related commands.
  /// Never call this with secrets, credentials, payment data, or raw transcripts.
  Future<void> rememberEpisode({
    required String label,
    required String description,
    List<String> links = const <String>[],
    String type = 'episode',
  }) async {
    final cleanLabel = label.trim();
    final cleanDescription = description.trim();
    if (cleanLabel.isEmpty ||
        cleanDescription.isEmpty ||
        cleanDescription.length > 240) {
      return;
    }
    final box = await _open();
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = 'episode_${now}_${cleanLabel.hashCode}';
    await box.put(id, <String, dynamic>{
      'id': id,
      'type': type,
      'label': cleanLabel,
      'description': cleanDescription,
      'links': links.take(8).toList(growable: false),
      'updatedAt': now,
    });
    await _prune(box);
  }

  Future<void> clearEpisodes() async => (await _open()).clear();

  List<_GraphNode> _staticNodes() {
    final nodes = <_GraphNode>[];
    final screens = AppKnowledge.screenIndex
        .split(', ')
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    final services = AppKnowledge.serviceIndex
        .split(', ')
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    for (final screen in screens) {
      final key = screen.replaceAll('_screen', '');
      nodes.add(
        _GraphNode(
          id: 'screen:$screen',
          type: 'screen',
          label: key.replaceAll('_', ' '),
          description: 'app screen $screen',
          links: <String>['service:chitti_section_registry'],
        ),
      );
    }
    for (final service in services) {
      nodes.add(
        _GraphNode(
          id: 'service:$service',
          type: 'service',
          label: service.replaceAll('_', ' '),
          description: 'runtime service $service',
          links: const <String>[],
        ),
      );
    }
    for (final collection in AppKnowledge.firestoreCollections) {
      nodes.add(
        _GraphNode(
          id: 'collection:$collection',
          type: 'data',
          label: collection.replaceAll('_', ' '),
          description: 'Firestore collection $collection',
          links: const <String>[],
        ),
      );
    }
    return nodes;
  }

  Set<String> _tokens(String text) => text
      .toLowerCase()
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((token) => token.length > 1)
      .toSet();

  /// Adds a small, deterministic vocabulary bridge for the phrases people
  /// actually use with Chitti. This is retrieval expansion, not model
  /// training: the original words remain intact and no external data is
  /// contacted. It lets Tamil/Tanglish commands reach English-labelled app
  /// nodes such as `call`, `browser`, and `WhatsApp`.
  Set<String> _expandedTokens(String text) {
    final tokens = _tokens(text);
    const aliases = <String, Set<String>>{
      'கால்': {'call', 'phone', 'dialer'},
      'அழை': {'call', 'phone', 'dialer'},
      'call': {'கால்', 'phone', 'dialer'},
      'வாட்ஸ்அப்': {'whatsapp', 'message', 'chat'},
      'whatsapp': {'வாட்ஸ்அப்', 'message', 'chat'},
      'சாட்': {'chat', 'conversation', 'whatsapp'},
      'browser': {'chrome', 'web', 'browser'},
      'chrome': {'browser', 'web'},
      'open': {'launch', 'navigate', 'திற'},
      'திற': {'open', 'launch', 'navigate'},
      'order': {'buy', 'checkout', 'ஆர்டர்'},
      'ஆர்டர்': {'order', 'buy', 'checkout'},
      'send': {'message', 'whatsapp', 'அனுப்பு'},
      'அனுப்பு': {'send', 'message', 'whatsapp'},
    };
    for (final token in tokens.toList(growable: false)) {
      tokens.addAll(aliases[token] ?? const <String>{});
    }
    return tokens;
  }

  Future<void> _prune(Box<dynamic> box) async {
    final entries = <Map<String, dynamic>>[];
    for (final key in box.keys.toList()) {
      final raw = box.get(key);
      if (raw is Map) {
        entries.add(Map<String, dynamic>.from(raw));
      }
    }
    entries.sort(
      (a, b) => (a['updatedAt'] as int? ?? 0)
          .compareTo(b['updatedAt'] as int? ?? 0),
    );
    final excess = entries.length - _maxEpisodes;
    for (var i = 0; i < excess; i++) {
      await box.delete(entries[i]['id']);
    }
  }
}

class _GraphNode {
  const _GraphNode({
    required this.id,
    required this.type,
    required this.label,
    required this.description,
    required this.links,
  });

  final String id;
  final String type;
  final String label;
  final String description;
  final List<String> links;

  int score(Set<String> tokens) {
    final haystack = '$type $label $description'.toLowerCase();
    return tokens.where(haystack.contains).length;
  }
}
