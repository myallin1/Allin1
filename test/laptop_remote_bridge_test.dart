import 'package:erode_superapp/services/chitti/laptop_remote_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LaptopRemoteCommandParser', () {
    test('detects explicit laptop prefixes without hijacking ordinary queries',
        () {
      final explicit1 =
          LaptopRemoteCommandParser.stripLaptopPrefix('on laptop click Two');
      expect(explicit1.explicitLaptopTarget, isTrue);
      expect(explicit1.innerCommand, 'click Two');

      final explicit2 = LaptopRemoteCommandParser.stripLaptopPrefix(
        'laptop-ல Calculator open pannu',
      );
      expect(explicit2.explicitLaptopTarget, isTrue);
      expect(explicit2.innerCommand, 'Calculator open pannu');

      final explicit3 =
          LaptopRemoteCommandParser.stripLaptopPrefix('laptop read screen');
      expect(explicit3.explicitLaptopTarget, isTrue);
      expect(explicit3.innerCommand, 'read screen');

      final ordinary =
          LaptopRemoteCommandParser.stripLaptopPrefix('laptop repair status');
      expect(ordinary.explicitLaptopTarget, isFalse);
      expect(ordinary.innerCommand, 'laptop repair status');
    });

    test('parses voice commands into structured DataChannel payloads', () {
      expect(
        LaptopRemoteCommandParser.parseVoiceCommand('read screen'),
        <String, dynamic>{'type': 'read_screen'},
      );
      expect(
        LaptopRemoteCommandParser.parseVoiceCommand('open calculator'),
        <String, dynamic>{'type': 'launch_app', 'app': 'calculator'},
      );
      expect(
        LaptopRemoteCommandParser.parseVoiceCommand('open chrome'),
        <String, dynamic>{'type': 'launch_app', 'app': 'chrome'},
      );
      expect(
        LaptopRemoteCommandParser.parseVoiceCommand('settings open pannu'),
        <String, dynamic>{'type': 'launch_app', 'app': 'settings'},
      );
      expect(
        LaptopRemoteCommandParser.parseVoiceCommand('click Two'),
        <String, dynamic>{
          'type': 'smart_click',
          'label': 'Two',
          'window': '',
        },
      );
      expect(
        LaptopRemoteCommandParser.parseVoiceCommand('type hello'),
        <String, dynamic>{
          'type': 'text',
          'text': 'hello',
          'verifyUia': true,
        },
      );
      expect(
        LaptopRemoteCommandParser.parseVoiceCommand('scroll down'),
        <String, dynamic>{
          'type': 'scroll',
          'dy': -240,
          'verifyUia': true,
        },
      );
      expect(
        LaptopRemoteCommandParser.parseVoiceCommand(
          'Calculator-ல 2 plus 2 போடு',
        ),
        <String, dynamic>{
          'type': 'uia_goal',
          'goal': 'Calculator-ல 2 plus 2 போடு',
        },
      );
    });
  });

  group('LaptopRemoteBridge', () {
    test('fails closed when disconnected or unauthorized', () async {
      final bridge = LaptopRemoteBridge.forTesting();
      final disconn = await bridge.sendCommandWithFeedback(
        <String, dynamic>{'type': 'read_screen'},
      );
      expect(disconn.sent, isFalse);

      bridge.testSender = (_) {};
      final locked = await bridge.sendCommandWithFeedback(
        <String, dynamic>{'type': 'read_screen'},
      );
      expect(locked.sent, isFalse);
      expect(locked.actionReport, contains('locked'));
    });

    test('forwards command, handles confirmation, and returns UIA feedback',
        () async {
      final bridge = LaptopRemoteBridge.forTesting();
      final sentPayloads = <Map<String, dynamic>>[];

      bridge.testSender = (payload) {
        sentPayloads.add(payload);
        if (payload['type'] == 'smart_click') {
          bridge.handleHostStatusMessage(<String, dynamic>{
            'type': 'status',
            'controlEnabled': true,
            'pinAuthorized': true,
            'needsConfirmation': 'Sensitive UPI screen — confirm Continue',
          });
        } else if (payload['type'] == 'confirm_response' &&
            payload['approved'] == true) {
          bridge.handleHostStatusMessage(<String, dynamic>{
            'type': 'status',
            'controlEnabled': true,
            'pinAuthorized': true,
            'actionReport': 'Clicked "Continue" at (70, 100).',
            'screenSummary': 'Window: Payment Confirmed',
            'actionChanged': true,
          });
        }
      };

      bridge.handleHostStatusMessage(<String, dynamic>{
        'type': 'status',
        'controlEnabled': true,
        'pinAuthorized': true,
      });
      expect(bridge.isReady, isTrue);

      final outcome = await bridge.sendCommandWithFeedback(
        <String, dynamic>{'type': 'smart_click', 'label': 'Continue'},
      );
      expect(outcome.sent, isTrue);
      expect(outcome.needsConfirmation, contains('confirm Continue'));
      expect(bridge.hasPendingConfirmation, isTrue);

      await bridge.sendConfirmationDecision(approved: true);
      expect(bridge.hasPendingConfirmation, isFalse);
      expect(bridge.lastReport, contains('Clicked "Continue"'));
      expect(bridge.lastScreenSummary, contains('Payment Confirmed'));
      expect(sentPayloads.last, <String, dynamic>{
        'type': 'confirm_response',
        'approved': true,
      });
    });
  });
}
