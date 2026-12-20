// ================================================================
// GuruSuggestionParser — extracts the [SUGGESTIONS: a | b | c] tag
// ================================================================
// NEW (CTO mandate — "Co-work Style Confirmation & Suggestions"): the
// system prompt (see GuruApiService.systemPrompt) instructs the model to
// end a reply with an optional `[SUGGESTIONS: opt one | opt two]` tag.
// This strips that tag out of the displayed text and returns the
// individual options, trimmed, so the UI can render them as tappable
// ActionChips instead of leaving the raw tag visible in the chat bubble.
class ParsedGuruReply {
  const ParsedGuruReply({required this.text, required this.suggestions});
  final String text;
  final List<String> suggestions;
}

class GuruSuggestionParser {
  static final RegExp _tag = RegExp(
    r'\[SUGGESTIONS:\s*(.*?)\]',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _rawToolCall = RegExp(
    r'<tool_call>[\s\S]*?</tool_call>',
    caseSensitive: false,
  );

  static ParsedGuruReply parse(String raw) {
    // Some OpenAI-compatible providers occasionally emit their internal
    // tool markup as ordinary text instead of a structured tool_calls
    // response. Never expose that protocol syntax in the chat UI. The
    // caller already attempted structured execution; at this point the
    // honest result is a recoverable plain-language failure, not markup.
    if (_rawToolCall.hasMatch(raw)) {
      return const ParsedGuruReply(
        text: 'I could not complete that action automatically. Please try again with a clearer command.',
        suggestions: <String>[],
      );
    }

    final match = _tag.firstMatch(raw);
    if (match == null) {
      return ParsedGuruReply(text: raw.trim(), suggestions: const []);
    }
    final optionsRaw = match.group(1) ?? '';
    final options = optionsRaw
        .split('|')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    final cleanText = raw.replaceRange(match.start, match.end, '').trim();
    return ParsedGuruReply(text: cleanText, suggestions: options);
  }
}
