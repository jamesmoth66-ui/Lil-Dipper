import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/local_date.dart';
import '../domain/categories.dart';
import '../domain/period_ranges.dart';
import '../domain/predictions.dart';
import 'database.dart';
import 'repositories.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final periodRepositoryProvider =
    Provider((ref) => PeriodRepository(ref.watch(databaseProvider)));
final entryRepositoryProvider =
    Provider((ref) => EntryRepository(ref.watch(databaseProvider)));
final settingsRepositoryProvider =
    Provider((ref) => SettingsRepository(ref.watch(databaseProvider)));

final periodsProvider = StreamProvider<List<PeriodRange>>(
  (ref) => ref.watch(periodRepositoryProvider).watchAll(),
);

final settingsProvider = StreamProvider<AppSettings>(
  (ref) => ref.watch(settingsRepositoryProvider).watch(),
);

final dayLogProvider = StreamProvider.family<DayLog, LocalDate>(
  (ref, day) => ref.watch(entryRepositoryProvider).watchDay(day),
);

/// Epoch days with entries in the month containing the given date.
final monthEntryDaysProvider = StreamProvider.family<Set<int>, LocalDate>((ref, month) {
  final first = month.firstOfMonth;
  return ref
      .watch(entryRepositoryProvider)
      .watchDaysWithEntries(first, first.addDays(first.daysInMonth - 1));
});

final positiveLhDaysProvider = StreamProvider<List<LocalDate>>(
  (ref) => ref
      .watch(entryRepositoryProvider)
      .watchDaysWith(Category.ovulationTest, 'positive'),
);

/// Recomputed whenever periods, settings or LH tests change. Null until the
/// first period is logged.
final predictionProvider = Provider<Prediction?>((ref) {
  final periods = ref.watch(periodsProvider).value;
  final settings = ref.watch(settingsProvider).value;
  if (periods == null || settings == null) return null;
  return Predictions.compute(
    PredictionInputs(
      periods: periods,
      statedCycleLength: settings.cycleLength,
      statedPeriodLength: settings.periodLength,
      positiveLhDays: ref.watch(positiveLhDaysProvider).value ?? const [],
    ),
    LocalDate.today(),
  );
});
