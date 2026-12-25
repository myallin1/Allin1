import 'package:erode_superapp/services/chitti/chitti_voice_dispatch_guard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('late callbacks cannot dispatch across ten turns', () {
    final guard = ChittiVoiceDispatchGuard();
    for (var i = 0; i < 10; i++) {
      final id = guard.beginSession();
      expect(guard.claimFinal(id - 1), isFalse);
      expect(guard.claimFinal(id), isTrue);
      expect(guard.claimFinal(id), isFalse);
    }
  });
  test('claims one final callback per listening session', () {
    final guard = ChittiVoiceDispatchGuard();
    final session = guard.beginSession();

    expect(guard.claimFinal(session), isTrue);
    expect(guard.claimFinal(session), isFalse);
  });

  test('allows a new session after the previous one was claimed', () {
    final guard = ChittiVoiceDispatchGuard();
    final first = guard.beginSession();
    expect(guard.claimFinal(first), isTrue);

    final second = guard.beginSession();
    expect(second, isNot(first));
    expect(guard.claimFinal(second), isTrue);
  });

  test('reset clears session history', () {
    final guard = ChittiVoiceDispatchGuard();
    final session = guard.beginSession();
    expect(guard.claimFinal(session), isTrue);

    guard.reset();
    final next = guard.beginSession();
    expect(next, 1);
    expect(guard.claimFinal(next), isTrue);
  });
}
