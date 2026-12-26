import 'dart:math' as math;

import 'package:flutter_contacts/flutter_contacts.dart';

/// Resolves natural voice/text call phrases to a device contact.
///
/// The speech layer should not require command syntax. For example, these
/// all carry the same intent:
///
///   * `call my Due Drop`
///   * `Chitti, my Due Drop call pannu`
///   * `dei chitti en due drop call pannuda`
///   * `டேய் சிட்டி என் டியூ ட்ராப் கால் பண்ணுடா`
///
/// This class only extracts and ranks a recipient. It never places a call;
/// the caller remains responsible for the existing permission/confirmation
/// and dialer pipeline.
class ChittiContactResolver {
  ChittiContactResolver._();

  static final RegExp _tamilCommandWords = RegExp(
    '(கால்|போன்|டயல்|டயலர்|அழைக்கவும்|அழை|பண்ணுடா|பண்ணுங்க|பண்ணு|'
    'பண்ண|என்னோட|எனக்கு|என்|க்கு|கிட்ட|தயவு செய்து|ப்ளீஸ்|சிட்டி|சித்தி|டேய்|டா)',
  );

  static final RegExp _latinCommandWords = RegExp(
    r'\b(call|phone|dial|dialer|contact|please|pls|kindly|my|me|en|'
    'ennoda|enoda|enakku|to|for|ku|ukku|pannu|panna|panra|panunga|'
    'pannunga|pannudu|pannuda|callu|dei|dey|hey|hi|hello|chitti|sitti|'
    r'chiti|ok|okay|just|now|to|the|a|an)\b',
    caseSensitive: false,
  );

  static String _clean(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r"['’`\-_/,:;.!?()\[\]{}]"), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _compact(String value) => value.replaceAll(' ', '');

  static String _transliterateTamilToLatin(String input) {
    // Lightweight phonetic mapping so Tamil-script STT of English contact names
    // (e.g. "டியூட்ராப்" -> "dudrop") matches Latin phonebook contacts.
    const map = <String, String>{
      'அ': 'a', 'ஆ': 'a', 'இ': 'i', 'ஈ': 'i', 'உ': 'u', 'ஊ': 'u',
      'எ': 'e', 'ஏ': 'e', 'ஐ': 'ai', 'ஒ': 'o', 'ஓ': 'o', 'ஔ': 'au',
      'க': 'k', 'ங': 'ng', 'ச': 's', 'ஞ': 'nj', 'ட': 'd', 'ண': 'n',
      'த': 't', 'ந': 'n', 'ப': 'p', 'ம': 'm', 'ய': 'y', 'ர': 'r',
      'ல': 'l', 'வ': 'v', 'ழ': 'zh', 'ள': 'l', 'ற': 'r', 'ன': 'n',
      'ஜ': 'j', 'ஷ': 'sh', 'ஸ': 's', 'ஹ': 'h',
      'ா': 'a', 'ி': 'i', 'ீ': 'i', 'ு': 'u', 'ூ': 'u',
      'ெ': 'e', 'ே': 'e', 'ை': 'ai', 'ொ': 'o', 'ோ': 'o', 'ௌ': 'au',
      '்': '',
    };
    final buf = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      buf.write(map[ch] ?? ch);
    }
    return buf.toString();
  }

  /// Simple phonetic normalizer so speech-to-text variants like
  /// `due drop`, `dew drop`, `dewdrop`, and `dudrop` converge to the same key.
  static String _phonetic(String value) {
    final latin = _transliterateTamilToLatin(_compact(value));
    final s = latin
        .replaceAll('iyu', 'u')
        .replaceAll('iy', 'i')
        .replaceAll('yu', 'u')
        .replaceAll('iu', 'u')
        .replaceAll('ew', 'u')
        .replaceAll('ue', 'u')
        .replaceAll('oo', 'u')
        .replaceAll('ou', 'u')
        .replaceAll('ee', 'i')
        .replaceAll('ea', 'i')
        .replaceAll('ph', 'f')
        .replaceAll('th', 't')
        .replaceAll('dh', 'd')
        .replaceAll('bh', 'b')
        .replaceAll('kh', 'k')
        .replaceAll('gh', 'g')
        .replaceAll('ck', 'k')
        .replaceAll('c', 'k')
        .replaceAll('z', 's')
        .replaceAll('w', 'v');
    // Collapse repeated consecutive characters (e.g. `dd` -> `d`).
    return s.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m.group(1)!);
  }

  static double _similarity(String a, String b) {
    if (a.isEmpty || b.isEmpty) return 0;
    if (a == b) return 1;
    final dist = _levenshtein(a, b);
    final maxLen = math.max(a.length, b.length);
    return 1.0 - (dist / maxLen);
  }

  static int _levenshtein(String a, String b) {
    final m = a.length;
    final n = b.length;
    var prev = List<int>.generate(n + 1, (j) => j);
    for (var i = 1; i <= m; i++) {
      final curr = List<int>.filled(n + 1, 0);
      curr[0] = i;
      for (var j = 1; j <= n; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        curr[j] = math.min(
          math.min(curr[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + cost,
        );
      }
      prev = curr;
    }
    return prev[n];
  }

  /// Returns only the recipient phrase, without the conversational wrapper.
  static String extractTarget(String utterance) {
    final value = _clean(utterance)
        .replaceAll(_tamilCommandWords, ' ')
        .replaceAll(_latinCommandWords, ' ');
    // Speech recognition commonly leaves these as separate trailing words.
    return value
        .replaceAll(
          RegExp(r'\b(da|daa|ya|naa|na|bro|boss|anna|akka|macha|machan)\b'),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Returns true if the utterance sounds like a call intent.
  static bool isCallIntent(String utterance) {
    final lower = utterance.toLowerCase();
    return lower.contains('call') ||
        lower.contains('dial') ||
        lower.contains('phone') ||
        lower.contains('கால்') ||
        lower.contains('போன்') ||
        lower.contains('டயல்') ||
        lower.contains('அழை');
  }

  /// Returns contacts ordered from the strongest recipient match to weakest.
  static List<Contact> rank(Iterable<Contact> contacts, String target) {
    final query = _clean(extractTarget(target));
    if (query.isEmpty) return const <Contact>[];
    final queryCompact = _compact(query);
    final queryPhonetic = _phonetic(query);
    final queryTokens = query.split(' ').where((w) => w.isNotEmpty).toSet();
    final scored = <({Contact contact, double score})>[];

    for (final contact in contacts) {
      if (contact.phones.isEmpty) continue;
      final name = _clean(contact.displayName);
      if (name.isEmpty) continue;
      final nameCompact = _compact(name);
      final namePhonetic = _phonetic(name);
      final nameTokens = name.split(' ').where((w) => w.isNotEmpty).toSet();
      final overlap = queryTokens.intersection(nameTokens).length;

      var score = 0.0;
      if (name == query) {
        score = 1.0;
      } else if (nameCompact == queryCompact) {
        score = 0.98;
      } else if (namePhonetic == queryPhonetic && queryPhonetic.length >= 3) {
        score = 0.95;
      } else if (name.contains(query) ||
          query.contains(name) ||
          nameCompact.contains(queryCompact) ||
          (queryPhonetic.length >= 3 && namePhonetic.contains(queryPhonetic)) ||
          (nameCompact.length >= 3 && queryCompact.contains(nameCompact))) {
        score = 0.9;
      } else if (overlap > 0) {
        score = overlap / queryTokens.length;
        if (nameTokens.length == overlap) score += 0.12;
      } else {
        // Fuzzy fallback for slight STT typos (e.g. "dewdrob" vs "dewdrop")
        // or when a filler like "my" was stripped from the query but kept in
        // the saved contact name (e.g. "My Dew Drop").
        var sim = _similarity(namePhonetic, queryPhonetic);
        if (nameTokens.length > 1) {
          final tailSim = _similarity(
            _phonetic(nameTokens.skip(1).join(' ')),
            queryPhonetic,
          );
          if (tailSim > sim) sim = tailSim;
        }
        if (sim >= 0.72) {
          score = sim * 0.85;
        }
      }
      if (score >= 0.55) scored.add((contact: contact, score: score));
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.map((item) => item.contact).toList(growable: false);
  }
}
