import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/core/hlc.dart';

void main() {
  test('string form sorts like the clock', () {
    final a = const Hlc(1700000000000, 5, 'dev-a');
    final b = const Hlc(1700000000000, 12, 'dev-a');
    final c = const Hlc(1700000000001, 0, 'dev-a');
    expect(a.compareTo(b) < 0 && b.compareTo(c) < 0, isTrue);
    final strings = [c, a, b].map((h) => h.toString()).toList()..sort();
    expect(strings, [a.toString(), b.toString(), c.toString()]);
    expect(Hlc.parse(b.toString()), b);
  });

  test('local ticks are strictly increasing even if wall time stalls or goes back', () {
    var wall = 1000;
    final clock = HlcClock(Hlc.zero('n1'), now: () => wall);
    final seen = <Hlc>[];
    for (var i = 0; i < 50; i++) {
      wall += [0, 1, -5, 3][i % 4];
      seen.add(clock.tick());
    }
    for (var i = 1; i < seen.length; i++) {
      expect(seen[i] > seen[i - 1], isTrue, reason: '${seen[i - 1]} → ${seen[i]}');
    }
  });

  test('receiving a remote clock moves past it', () {
    final clock = HlcClock(Hlc.zero('a'), now: () => 100);
    final remote = const Hlc(500, 7, 'b');
    final after = clock.observe(remote);
    expect(after > remote, isTrue);
    expect(clock.tick() > after, isTrue);
  });

  test('a remote clock far in the future is clamped', () {
    final clock = HlcClock(Hlc.zero('a'), now: () => 0);
    final bogus = Hlc(Duration(days: 365).inMilliseconds, 0, 'b');
    final after = clock.observe(bogus);
    expect(after.millis, Hlc.maxDrift.inMilliseconds);
  });

  test('ties are broken by node so all devices agree', () {
    const x = Hlc(10, 0, 'aaa');
    const y = Hlc(10, 0, 'bbb');
    expect(y > x, isTrue);
    expect(x == y, isFalse);
  });

  test('random interleavings of two devices stay causally ordered', () {
    final rng = Random(42);
    var wallA = 0, wallB = 0;
    final a = HlcClock(Hlc.zero('a'), now: () => wallA);
    final b = HlcClock(Hlc.zero('b'), now: () => wallB);
    for (var i = 0; i < 500; i++) {
      wallA += rng.nextInt(5) - 1; // drifting, sometimes backwards
      wallB += rng.nextInt(5) - 1;
      if (rng.nextBool()) {
        final sent = a.tick();
        final got = b.observe(sent);
        expect(got > sent, isTrue);

      } else {
        final sent = b.tick();
        final got = a.observe(sent);
        expect(got > sent, isTrue);

      }
    }
  });
}
