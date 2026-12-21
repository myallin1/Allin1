import 'package:erode_superapp/services/chitti/chitti_screen_agent.dart';
import 'package:erode_superapp/services/chitti/chitti_screen_loop.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChittiScreenStep.parse', () {
    test('parses clean JSON step', () {
      final step = ChittiScreenStep.parse(
        '{"action":"click","target":"OK","done":false}',
      );
      expect(step, isNotNull);
      expect(step!.action, 'click');
      expect(step.target, 'OK');
      expect(step.done, isFalse);
    });

    test('parses fenced JSON step with prose', () {
      final step = ChittiScreenStep.parse(
        'Sure!\n```json\n{"action":"scroll","target":"down","done":false}\n```',
      );
      expect(step, isNotNull);
      expect(step!.action, 'scroll');
      expect(step.target, 'down');
    });

    test('returns null on unreadable reply', () {
      expect(ChittiScreenStep.parse('not json at all'), isNull);
      expect(ChittiScreenStep.parse(''), isNull);
    });
  });

  group('ChittiScreenAgent safety gate for fast-path labels', () {
    test('gates sensitive payment/transfer screen clicks', () {
      final decision = ChittiScreenAgent.assess(
        actionType: 'click',
        targetText: 'Send',
        screenText: 'UPI Pay Rs 5000 to Vendor. Cancel / Send',
      );
      expect(decision.needsConfirmation, isTrue);
    });

    test('allows harmless navigation clicks', () {
      final decision = ChittiScreenAgent.assess(
        actionType: 'click',
        targetText: 'Next',
        screenText: 'Welcome to Tutorial. Skip / Next',
      );
      expect(decision.needsConfirmation, isFalse);
    });
  });
}
