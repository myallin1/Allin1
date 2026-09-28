// Reads a customer's used-phone photos with a vision model (Gemini, via the
// same key resolution Chitti uses) and reports what it SEES — screen, body,
// whether it looks like the declared model. It never decides the price:
// used_phone_valuation.dart does that from these findings, so the money
// logic stays deterministic and testable, and a model hallucinating a
// number can never reach the customer.
//
// Returns null on any failure (no key, network, unreadable reply). The
// caller then falls back to the customer's own answers.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'chitti/chitti_model_provider.dart';
import 'guru_api_service.dart';
import 'used_phone_valuation.dart';

class PhoneVisionReport {
  const PhoneVisionReport({
    required this.screen,
    required this.body,
    required this.matchesModel,
    required this.suggestedGrade,
    required this.issues,
    required this.notes,
    required this.modelLabel,
  });

  /// 'intact' | 'scratched' | 'cracked' | 'unclear'
  final String screen;

  /// 'clean' | 'minor_scratches' | 'dents' | 'back_glass_broken' | 'unclear'
  final String body;

  /// 'yes' | 'no' | 'unsure'
  final String matchesModel;

  /// One of kConditionFactor's keys, or null when the photo was unclear.
  final String? suggestedGrade;

  final Set<PhoneIssue> issues;

  /// One short sentence for the customer.
  final String notes;

  /// Which AI read it — shown to the customer ("Checked by Gemini").
  final String modelLabel;
}

const Map<String, PhoneIssue> _kIssueByKey = {
  'screen_damage': PhoneIssue.screenDamage,
  'body_damage': PhoneIssue.bodyDamage,
};

/// Parses the model's JSON reply. Public so it can be unit-tested without
/// a network call.
PhoneVisionReport? parsePhoneVisionReply(String raw, String modelLabel) {
  try {
    final cleaned = raw.replaceAll(RegExp('```json|```'), '').trim();
    final start = cleaned.indexOf('{');
    final end = cleaned.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    final j =
        jsonDecode(cleaned.substring(start, end + 1)) as Map<String, dynamic>;

    String pick(String key, List<String> allowed, String fallback) {
      final v = (j[key] as String?)?.trim().toLowerCase() ?? '';
      return allowed.contains(v) ? v : fallback;
    }

    final screen = pick(
        'screen', ['intact', 'scratched', 'cracked', 'unclear'], 'unclear');
    final body = pick(
      'body',
      ['clean', 'minor_scratches', 'dents', 'back_glass_broken', 'unclear'],
      'unclear',
    );
    final matches = pick('matches_model', ['yes', 'no', 'unsure'], 'unsure');

    final rawGrade = (j['grade'] as String?)?.trim() ?? '';
    final grade = kConditionFactor.keys.firstWhere(
      (g) => g.toLowerCase() == rawGrade.toLowerCase(),
      orElse: () => '',
    );

    // Derive damage from the structured fields rather than trusting a
    // free-form list, so an ambiguous reply cannot invent a deduction.
    final issues = <PhoneIssue>{
      if (screen == 'cracked') PhoneIssue.screenDamage,
      if (body == 'dents' || body == 'back_glass_broken') PhoneIssue.bodyDamage,
    };
    final listed = j['issues'];
    if (listed is List) {
      for (final k in listed) {
        final issue = _kIssueByKey[k.toString().trim().toLowerCase()];
        if (issue != null) issues.add(issue);
      }
    }

    var notes = (j['notes'] as String?)?.trim() ?? '';
    if (notes.length > 160) notes = '${notes.substring(0, 157)}...';

    return PhoneVisionReport(
      screen: screen,
      body: body,
      matchesModel: matches,
      suggestedGrade: grade.isEmpty ? null : grade,
      issues: issues,
      notes: notes,
      modelLabel: modelLabel,
    );
  } catch (_) {
    return null;
  }
}

class PhoneConditionVisionService {
  PhoneConditionVisionService._();
  static final PhoneConditionVisionService instance =
      PhoneConditionVisionService._();

  static const Duration _timeout = Duration(seconds: 30);
  static final GuruApiService _keys = GuruApiService();

  Future<PhoneVisionReport?> assess({
    required List<Uint8List> photos,
    required String declaredModel,
  }) async {
    if (photos.isEmpty) return null;
    final backend = await _keys.resolveBackendDirect(needsVision: true);
    // The Anthropic backend uses a different wire format; everything else
    // here speaks OpenAI-compatible chat completions.
    if (backend == null || backend.model.id == 'anthropic') return null;

    final prompt = 'You are inspecting photos of a used mobile phone that a '
        'customer wants to sell. The customer says it is: "$declaredModel". '
        'Look only at what is visible. Reply with ONLY strict JSON, no other '
        'text: {"screen": "intact|scratched|cracked|unclear", '
        '"body": "clean|minor_scratches|dents|back_glass_broken|unclear", '
        '"matches_model": "yes|no|unsure", '
        '"grade": "Like New|Excellent|Good|Fair", '
        '"issues": ["screen_damage"|"body_damage"], '
        '"notes": "<one short sentence for the customer about the condition>"}. '
        'Use "unclear" when the photo does not show that part. Never guess a price.';

    try {
      final response = await http
          .post(
            Uri.parse(backend.model.endpoint),
            headers: chittiRequestHeaders(
              model: backend.model,
              apiKey: backend.key,
            ),
            body: jsonEncode(<String, dynamic>{
              'model': backend.model.visionModel,
              'messages': [
                {
                  'role': 'user',
                  'content': [
                    {'type': 'text', 'text': prompt},
                    for (final p in photos.take(3))
                      {
                        'type': 'image_url',
                        'image_url': {
                          'url': 'data:image/jpeg;base64,${base64Encode(p)}',
                        },
                      },
                  ],
                },
              ],
              'temperature': 0,
              'max_tokens': 300,
            }),
          )
          .timeout(_timeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        debugPrint(
          '[PhoneVision] ${response.statusCode}: '
          '${response.body.length > 300 ? response.body.substring(0, 300) : response.body}',
        );
        return null;
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final choices = body['choices'] as List<dynamic>? ?? const [];
      if (choices.isEmpty) return null;
      final content = ((choices.first as Map<String, dynamic>)['message']
              as Map<String, dynamic>?)?['content']
          ?.toString();
      if (content == null || content.trim().isEmpty) return null;
      return parsePhoneVisionReply(
          content, backend.model.label.split(' ').first);
    } catch (e) {
      debugPrint('[PhoneVision] assess failed: $e');
      return null;
    }
  }
}
