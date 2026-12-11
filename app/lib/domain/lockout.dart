/// How long PIN entry is blocked after repeated failures. Persisted, so
/// restarting the app doesn't reset it (audit F4).
abstract final class Lockout {
  static const freeAttempts = 5;
  static const firstDelay = Duration(seconds: 30);
  static const maxDelay = Duration(hours: 1);

  /// Delay after the [failures]th consecutive wrong PIN: none for the first
  /// four, then 30 s, doubling each time, capped at an hour.
  static Duration delayAfter(int failures) {
    if (failures < freeAttempts) return Duration.zero;
    final doublings = failures - freeAttempts;
    if (doublings >= 7) return maxDelay; // 30 s × 2^7 > 1 h
    final d = firstDelay * (1 << doublings);
    return d > maxDelay ? maxDelay : d;
  }
}
