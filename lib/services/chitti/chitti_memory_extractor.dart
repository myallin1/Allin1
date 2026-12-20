// lib/services/chitti/chitti_memory_extractor.dart
//
// Pure-Dart, zero-API-cost memory extractor for Chitti's brain pipeline:
//   Chitti -> Memory Extractor -> Knowledge Graph -> Context Retrieval
//   -> Planner -> Tool Action -> Verification -> Memory Update
//
// Safety:
// - Never stores API keys, tokens, OTPs, PINs, passwords, or secrets.
// - Separates corrections, preferences, facts, and verified workflows with
//   explicit confidence scores and expiry windows.
import 'package:flutter/foundation.dart';

enum ChittiMemoryKind { fact, preference, correction, workflow }

@immutable
class ChittiMemoryCandidate {
  const ChittiMemoryCandidate({
    required this.kind,
    required this.key,
    required this.value,
    required this.confidence,
    this.sensitive = false,
    this.expiresAt,
  });

  final ChittiMemoryKind kind;
  final String key;
  final String value;
  final double confidence;
  final bool sensitive;
  final DateTime? expiresAt;

  String toSummaryLine() => '[${kind.name}] $key: $value';

  Map<String, dynamic> toMap() => <String, dynamic>{
        'kind': kind.name,
        'key': key,
        'value': value,
        'confidence': confidence,
        'sensitive': sensitive,
        if (expiresAt != null) 'expiresAt': expiresAt!.toIso8601String(),
      };
}

class ChittiMemoryExtractor {
  ChittiMemoryExtractor._();

  static final RegExp _secretPattern = RegExp(
    r'\b(sk-[a-zA-Z0-9_-]{8,}|gsk_[a-zA-Z0-9_-]{8,}|AIza[a-zA-Z0-9_-]{12,}|'
    r'ghp_[a-zA-Z0-9_-]{12,}|password\s*[:=]|otp\s*[:=]?\s*\d{4,6}|'
    r'pin\s*[:=]?\s*\d{4,6}|cvv\s*[:=]?\s*\d{3,4})\b',
    caseSensitive: false,
  );

  static final RegExp _correctionPattern = RegExp(
    r'\b(no[, ]+i meant|not that|instead of|wrong contact|actually call|'
    r'correction)\b|இல்ல\s*,?|தப்பு|மாத்தி',
    caseSensitive: false,
  );

  static final RegExp _preferencePattern = RegExp(
    r'\b(always|prefer|from now on|remember that|remember|by default)\b|'
    r'எப்பவும்|நினைவு\s*வச்சுக்கோ',
    caseSensitive: false,
  );

  /// Returns true if [text] appears to contain credentials, OTPs, or secrets.
  static bool containsSecret(String text) => _secretPattern.hasMatch(text);

  /// Extracts safe, structured memory candidates from a single user utterance.
  /// Returns an empty list for short chatter or any text containing secrets.
  static List<ChittiMemoryCandidate> extractFromTurn({
    required String userText,
    String? verifiedAction,
    DateTime? now,
  }) {
    final clean = userText.trim();
    if (clean.length < 6 || containsSecret(clean)) {
      return const <ChittiMemoryCandidate>[];
    }
    final ts = now ?? DateTime.now();
    final out = <ChittiMemoryCandidate>[];

    if (_correctionPattern.hasMatch(clean)) {
      out.add(
        ChittiMemoryCandidate(
          kind: ChittiMemoryKind.correction,
          key: _normalizeKey(clean),
          value: clean,
          confidence: 0.9,
          expiresAt: ts.add(const Duration(days: 180)),
        ),
      );
    } else if (_preferencePattern.hasMatch(clean)) {
      out.add(
        ChittiMemoryCandidate(
          kind: ChittiMemoryKind.preference,
          key: _normalizeKey(clean),
          value: clean,
          confidence: 0.85,
          expiresAt: ts.add(const Duration(days: 180)),
        ),
      );
    }

    if (verifiedAction != null && verifiedAction.trim().isNotEmpty) {
      final action = verifiedAction.trim();
      out.add(
        ChittiMemoryCandidate(
          kind: ChittiMemoryKind.workflow,
          key: 'workflow:${_normalizeKey(action)}',
          value: '$clean => $action',
          confidence: 0.8,
          expiresAt: ts.add(const Duration(days: 90)),
        ),
      );
    }

    return out;
  }

  /// Merges [incoming] into [existing], boosting confidence on duplicates and
  /// letting explicit corrections overwrite older matching keys.
  static List<ChittiMemoryCandidate> mergeCandidates(
    List<ChittiMemoryCandidate> existing,
    List<ChittiMemoryCandidate> incoming,
  ) {
    final byKey = <String, ChittiMemoryCandidate>{
      for (final item in existing) item.key: item,
    };

    for (final next in incoming) {
      if (next.sensitive || containsSecret(next.value)) continue;
      final prev = byKey[next.key];
      if (prev == null) {
        byKey[next.key] = next;
        continue;
      }
      if (next.kind == ChittiMemoryKind.correction ||
          next.value == prev.value) {
        byKey[next.key] = ChittiMemoryCandidate(
          kind: next.kind,
          key: next.key,
          value: next.value,
          confidence: (prev.confidence + 0.05).clamp(0.0, 0.99),
          expiresAt: next.expiresAt ?? prev.expiresAt,
        );
      } else if (next.confidence >= prev.confidence) {
        byKey[next.key] = next;
      }
    }

    return byKey.values.toList(growable: false);
  }

  static String _normalizeKey(String input) {
    final words = input
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\s\u0B80-\u0BFF]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 2)
        .take(5)
        .toList();
    return words.isEmpty ? 'note' : words.join('_');
  }
}
