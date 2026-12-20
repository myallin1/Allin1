// Deterministic speech preparation shared by every Chitti voice surface.
class ChittiSpeechTextService {
  ChittiSpeechTextService._();

  static const Map<String, String> _spokenTokens = <String, String>{
    '₹': ' ரூபாய் ',
    'Rs.': ' ரூபாய் ',
    'Rs': ' ரூபாய் ',
    'INR': ' ரூபாய் ',
    'OTP': ' ஓ டி பி ',
    'UPI': ' யூ பி ஐ ',
    'GPS': ' ஜி பி எஸ் ',
    'AI': ' ஏ ஐ ',
    'API': ' ஏ பி ஐ ',
    'TTS': ' டி டி எஸ் ',
  };

  /// Normalizes symbols and acronyms for phone/neural TTS without changing
  /// the visible chat text.
  static String prepare(String input) {
    var text = input.trim();
    if (text.isEmpty) return text;
    for (final entry in _spokenTokens.entries) {
      text = text.replaceAll(entry.key, entry.value);
    }
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String cacheKey(String input, String locale) =>
      '${locale.trim().toLowerCase()}:${prepare(input).toLowerCase()}';
}
