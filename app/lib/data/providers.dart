import 'dart:async';

import 'package:drift/drift.dart' show LazyDatabase;
import 'package:flutter/foundation.dart' show FlutterError, FlutterErrorDetails, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/local_date.dart';
import '../domain/categories.dart';
import '../domain/period_ranges.dart';
import '../domain/predictions.dart';
import '../domain/reminder_plan.dart';
import '../domain/today_insights.dart';
import '../services/reminder_service.dart';
import 'backup.dart';
import 'database.dart';
import 'app_db.dart';
import 'repositories.dart';
import 'secret_store.dart';

/// Device keystore for the database key (overridden in tests).
final secretStoreProvider = Provider<SecretStore>((ref) => OsSecretStore());

/// The encrypted app database. Opening is lazy: the key is fetched (or
/// created) and a legacy plaintext file encrypted on first use.
final databaseProvider = Provider<AppDatabase>((ref) {
  final secrets = ref.watch(secretStoreProvider);
  final db = AppDatabase(LazyDatabase(() => openAppDatabase(secrets)));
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

/// Everything logged in the last ~13 months, for Insights patterns.
final recentLogsProvider = StreamProvider<Map<int, Map<Category, Set<String>>>>((ref) {
  final today = ref.watch(todayProvider);
  return ref.watch(entryRepositoryProvider).watchRange(today.addDays(-400), today);
});

final positiveLhDaysProvider = StreamProvider<List<LocalDate>>(
  (ref) => ref
      .watch(entryRepositoryProvider)
      .watchDaysWith(Category.ovulationTest, 'positive'),
);

/// Epoch days with a pill logged as taken.
final pillTakenDaysProvider = StreamProvider<Set<int>>(
  (ref) => ref
      .watch(entryRepositoryProvider)
      .watchDaysWith(Category.pill, 'taken')
      .map((days) => {for (final d in days) d.epochDay}),
);

/// Recomputed whenever periods, settings or LH tests change. Null until the
/// first period is logged.
/// Today's local date. Refreshes itself just after midnight; the app shell
/// also invalidates it on resume (audit F6: "today" went stale overnight).
final todayProvider = Provider<LocalDate>((ref) {
  final now = DateTime.now();
  final midnight = DateTime(now.year, now.month, now.day + 1);
  final timer = Timer(midnight.difference(now) + const Duration(seconds: 1), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return LocalDate.fromDateTime(now);
});

final predictionProvider = Provider<Prediction?>((ref) {
  final periods = ref.watch(periodsProvider).value;
  final settings = ref.watch(settingsProvider).value;
  if (periods == null || settings == null) return null;
  final prediction = Predictions.compute(
    PredictionInputs(
      periods: periods,
      statedCycleLength: settings.cycleLength,
      statedPeriodLength: settings.periodLength,
      positiveLhDays: ref.watch(positiveLhDaysProvider).value ?? const [],
    ),
    ref.watch(todayProvider),
  );
  // On the pill there is usually no ovulation to estimate.
  return settings.pillPack == null ? prediction : prediction?.withoutFertileWindows();
});

final backupServiceProvider = Provider((ref) => BackupService(ref.watch(databaseProvider)));

final reminderServiceProvider = Provider((ref) => ReminderService());

/// What should be scheduled right now; HomeShell applies changes.
final reminderPlanProvider = Provider<List<PlannedReminder>>((ref) {
  final settings = ref.watch(settingsProvider).value;
  if (settings == null) return const [];
  ref.watch(todayProvider);
  final now = DateTime.now();
  // Web: the service worker shows today's period reminder with the first push
  // of the day, so keep it in the plan even after its own time has passed.
  // While the pill log loads, plan as if not taken: an extra reminder is
  // better than a missing one.
  final taken = ref.watch(pillTakenDaysProvider).value ?? const <int>{};
  return planReminders(settings, ref.watch(predictionProvider),
      kIsWeb ? DateTime(now.year, now.month, now.day) : now,
      pillTaken: taken);
});

/// Up to three insight cards for Today, without the ones hidden in
/// settings. Null while anything is still loading, so nothing flashes.
final todayInsightsProvider = Provider<List<TodayInsight>?>((ref) {
  final periods = ref.watch(periodsProvider).value;
  final logs = ref.watch(recentLogsProvider).value;
  final settings = ref.watch(settingsProvider).value;
  if (periods == null || logs == null || settings == null) return null;
  final hidden = settings.hiddenCards;
  // The cards are extras: if working them out ever fails, report it and show
  // none, rather than letting the error take the whole Today screen down.
  try {
    return todayInsights(
      periods: periods,
      logs: logs,
      today: ref.watch(todayProvider),
      pill: settings.pillPack != null,
      tags: settings.tagLabels,
      max: 99,
    ).where((i) => !hidden.contains(i.id)).take(3).toList();
  } catch (e, st) {
    FlutterError.reportError(FlutterErrorDetails(exception: e, stack: st, library: 'today insights'));
    return const [];
  }
});
