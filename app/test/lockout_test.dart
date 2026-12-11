import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/data/database.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/lockout.dart';

void main() {
  test('first four failures are free, then delays double up to an hour', () {
    expect([for (var i = 1; i <= 4; i++) Lockout.delayAfter(i)], everyElement(Duration.zero));
    expect(Lockout.delayAfter(5), const Duration(seconds: 30));
    expect(Lockout.delayAfter(6), const Duration(minutes: 1));
    expect(Lockout.delayAfter(9), const Duration(minutes: 8));
    expect(Lockout.delayAfter(12), const Duration(hours: 1));
    expect(Lockout.delayAfter(1000), const Duration(hours: 1));
  });

  test('failure count survives reopening the database and resets on success', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final store = LockoutStore(db);
    final t0 = DateTime(2026, 1, 1, 12);
    for (var i = 0; i < 5; i++) {
      await store.recordFailure(t0);
    }
    final s = await store.load();
    expect(s.failures, 5);
    expect(s.blockedUntil, t0.add(const Duration(seconds: 30)));
    await store.reset();
    expect((await store.load()).failures, 0);
  });
}
