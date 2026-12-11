/// Hybrid logical clock (Kulkarni et al.): a timestamp that follows wall time
/// but never goes backwards and orders concurrent writes across devices.
///
/// Encoded as fixed-width text so string order equals clock order:
/// `<15-digit millis>-<5-digit counter>-<node>`.
class Hlc implements Comparable<Hlc> {
  const Hlc(this.millis, this.counter, this.node)
      : assert(counter >= 0 && counter <= 99999);

  final int millis;
  final int counter;
  final String node;

  /// Remote clocks further ahead than this are treated as faulty and
  /// clamped when merging, so one bad device clock can't freeze others.
  static const maxDrift = Duration(hours: 24);

  factory Hlc.zero(String node) => Hlc(0, 0, node);

  factory Hlc.parse(String s) {
    final first = s.indexOf('-');
    final second = s.indexOf('-', first + 1);
    if (first != 15 || second != 21) throw FormatException('Bad HLC', s);
    return Hlc(
      int.parse(s.substring(0, first)),
      int.parse(s.substring(first + 1, second)),
      s.substring(second + 1),
    );
  }

  /// From a pre-HLC wall-clock timestamp (used when migrating old rows).
  factory Hlc.fromDateTime(DateTime t, String node) =>
      Hlc(t.toUtc().millisecondsSinceEpoch, 0, node);

  /// Clock for a local event at wall time [now].
  Hlc send(int now) {
    if (now > millis) return Hlc(now, 0, node);
    return _bump(millis, counter + 1);
  }

  /// Clock after observing [remote] at wall time [now].
  Hlc receive(Hlc remote, int now) {
    final remoteMillis = remote.millis > now + maxDrift.inMilliseconds
        ? now + maxDrift.inMilliseconds
        : remote.millis;
    final m = [millis, remoteMillis, now].reduce((a, b) => a > b ? a : b);
    final int c;
    if (m == millis && m == remoteMillis) {
      c = (counter > remote.counter ? counter : remote.counter) + 1;
    } else if (m == millis) {
      c = counter + 1;
    } else if (m == remoteMillis) {
      c = remote.counter + 1;
    } else {
      c = 0;
    }
    return _bump(m, c);
  }

  Hlc _bump(int m, int c) => c > 99999 ? Hlc(m + 1, 0, node) : Hlc(m, c, node);

  @override
  int compareTo(Hlc other) {
    final m = millis.compareTo(other.millis);
    if (m != 0) return m;
    final c = counter.compareTo(other.counter);
    if (c != 0) return c;
    return node.compareTo(other.node);
  }

  bool operator >(Hlc other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) => other is Hlc && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(millis, counter, node);

  @override
  String toString() =>
      '${millis.toString().padLeft(15, '0')}-${counter.toString().padLeft(5, '0')}-$node';
}

/// The device's clock state; every local write takes the next timestamp.
class HlcClock {
  HlcClock(this._last, {int Function()? now})
      : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  Hlc _last;
  final int Function() _now;

  Hlc get last => _last;
  String get node => _last.node;

  Hlc tick() => _last = _last.send(_now());

  Hlc observe(Hlc remote) => _last = _last.receive(remote, _now());
}
