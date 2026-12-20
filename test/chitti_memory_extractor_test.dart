import 'package:erode_superapp/services/chitti/chitti_memory_extractor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('extracts preference memory from explicit user instruction', () {
    final res = ChittiMemoryExtractor.extractFromTurn(
      userText: 'Always use Groq first for fast commands',
    );
    expect(res.length, 1);
    expect(res.first.kind, ChittiMemoryKind.preference);
    expect(res.first.confidence, greaterThanOrEqualTo(0.8));
  });

  test('extracts correction memory in English and Tamil', () {
    final en = ChittiMemoryExtractor.extractFromTurn(
      userText: 'No, I meant call Dew Drop not DS',
    );
    final ta = ChittiMemoryExtractor.extractFromTurn(
      userText: 'இல்ல, அதை மாத்தி பண்ணு',
    );
    expect(en.first.kind, ChittiMemoryKind.correction);
    expect(ta.first.kind, ChittiMemoryKind.correction);
  });

  test('blocks API keys, OTPs, and PINs from entering memory', () {
    expect(
      ChittiMemoryExtractor.extractFromTurn(
        userText: 'Remember my key sk-1234567890abcdef',
      ),
      isEmpty,
    );
    expect(
      ChittiMemoryExtractor.extractFromTurn(
        userText: 'Always remember OTP 482910 for login',
      ),
      isEmpty,
    );
    expect(
      ChittiMemoryExtractor.extractFromTurn(
        userText: 'Remember my PIN 1234',
      ),
      isEmpty,
    );
  });

  test('records verified workflow patterns when action succeeds', () {
    final res = ChittiMemoryExtractor.extractFromTurn(
      userText: 'Call Dew Drop',
      verifiedAction: 'placeCall Dew Drop',
    );
    expect(res.any((c) => c.kind == ChittiMemoryKind.workflow), isTrue);
  });

  test('mergeCandidates boosts confidence on repeated facts', () {
    const first = ChittiMemoryCandidate(
      kind: ChittiMemoryKind.preference,
      key: 'always_use_groq',
      value: 'Always use Groq',
      confidence: 0.85,
    );
    final merged = ChittiMemoryExtractor.mergeCandidates([first], [first]);
    expect(merged.length, 1);
    expect(merged.first.confidence, greaterThan(0.85));
  });

  test('mergeCandidates allows correction to overwrite prior value', () {
    const oldItem = ChittiMemoryCandidate(
      kind: ChittiMemoryKind.preference,
      key: 'call_drop',
      value: 'Call DS',
      confidence: 0.9,
    );
    const fixItem = ChittiMemoryCandidate(
      kind: ChittiMemoryKind.correction,
      key: 'call_drop',
      value: 'Call Dew Drop',
      confidence: 0.9,
    );
    final merged = ChittiMemoryExtractor.mergeCandidates([oldItem], [fixItem]);
    expect(merged.length, 1);
    expect(merged.first.value, 'Call Dew Drop');
    expect(merged.first.kind, ChittiMemoryKind.correction);
  });
}
