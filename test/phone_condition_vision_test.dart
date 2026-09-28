import 'package:erode_superapp/services/phone_condition_vision_service.dart';
import 'package:erode_superapp/services/used_phone_valuation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses a clean reply', () {
    final r = parsePhoneVisionReply(
      '{"screen":"cracked","body":"minor_scratches","matches_model":"yes",'
          '"grade":"Fair","issues":["screen_damage"],"notes":"Crack at top left."}',
      'Gemini',
    )!;
    expect(r.screen, 'cracked');
    expect(r.body, 'minor_scratches');
    expect(r.matchesModel, 'yes');
    expect(r.suggestedGrade, 'Fair');
    expect(r.issues, {PhoneIssue.screenDamage});
    expect(r.notes, 'Crack at top left.');
    expect(r.modelLabel, 'Gemini');
  });

  test('tolerates markdown fences and surrounding prose', () {
    final r = parsePhoneVisionReply(
      'Here you go:\n```json\n{"screen":"intact","body":"clean",'
          '"matches_model":"unsure","grade":"like new","issues":[],"notes":""}\n```',
      'Gemini',
    )!;
    expect(r.screen, 'intact');
    expect(r.suggestedGrade, 'Like New');
    expect(r.issues, isEmpty);
  });

  test('damage is derived from structure, not invented', () {
    final r = parsePhoneVisionReply(
      '{"screen":"intact","body":"back_glass_broken","matches_model":"yes",'
          '"grade":"Good","issues":["battery","made_up"],"notes":"x"}',
      'Gemini',
    )!;
    // Only a known key or a structured field can add a deduction.
    expect(r.issues, {PhoneIssue.bodyDamage});
  });

  test('unknown values fall back safely', () {
    final r = parsePhoneVisionReply(
      '{"screen":"shiny","body":"??","matches_model":"maybe","grade":"Mint"}',
      'Gemini',
    )!;
    expect(r.screen, 'unclear');
    expect(r.body, 'unclear');
    expect(r.matchesModel, 'unsure');
    expect(r.suggestedGrade, isNull);
    expect(r.issues, isEmpty);
  });

  test('garbage returns null so the caller falls back', () {
    expect(parsePhoneVisionReply('sorry, I cannot help', 'Gemini'), isNull);
    expect(parsePhoneVisionReply('{not json', 'Gemini'), isNull);
  });

  test('long notes are trimmed', () {
    final r = parsePhoneVisionReply(
      '{"screen":"intact","body":"clean","notes":"${'a' * 400}"}',
      'Gemini',
    )!;
    expect(r.notes.length, lessThanOrEqualTo(160));
  });
}
