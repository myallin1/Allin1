/// Prevents speech recognizers that emit duplicate final callbacks from
/// dispatching the same command twice.
class ChittiVoiceDispatchGuard {
  int _nextSession = 0;
  int _handledSession = -1;

  int beginSession() => ++_nextSession;

  bool claimFinal(int sessionId) {
    if (_handledSession == sessionId) return false;
    _handledSession = sessionId;
    return true;
  }

  void reset() {
    _nextSession = 0;
    _handledSession = -1;
  }
}
