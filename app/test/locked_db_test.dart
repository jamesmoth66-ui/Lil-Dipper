import 'package:drift/drift.dart' show LazyDatabase;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/data/app_db.dart';
import 'package:lil_dipper/data/database.dart';
import 'package:lil_dipper/data/providers.dart';
import 'package:lil_dipper/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('a database that cannot be opened reports its error promptly', () async {
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWith((ref) => AppDatabase(
          LazyDatabase(() async => throw DatabaseLockedException('test')))),
    ]);
    addTearDown(container.dispose);
    final sub = container.listen(settingsProvider, (_, _) {});
    addTearDown(sub.close);
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (!container.read(settingsProvider).hasError && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    // Riverpod keeps retrying (isLoading stays true); the app shows the error
    // whenever there is one and no data (main.dart, _Root).
    final state = container.read(settingsProvider);
    expect(state.hasError, isTrue, reason: 'no error after 2 s: $state');
    expect(state.hasValue, isFalse);
    expect(state.error, isA<DatabaseLockedException>());
  });

  testWidgets('the app explains a locked database instead of spinning', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => Stream.error(DatabaseLockedException('test'))),
      ],
      child: const MediaQuery(data: MediaQueryData(disableAnimations: true), child: LilDipperApp()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('no longer has'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
