import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';
import '../data/providers.dart';
import '../data/repositories.dart';
import '../domain/categories.dart';
import '../domain/period_ranges.dart';
import '../domain/predictions.dart';
import 'day_log_sheet.dart';
import 'theme.dart';

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final periods = ref.watch(periodsProvider).value ?? const [];
    final log = ref.watch(dayLogProvider(today)).value;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    final cycleDay = PeriodRanges.cycleDay(periods, today);
    final current = PeriodRanges.latestStartedBy(periods, today);
    final onPeriod = current != null && current.contains(today);
    final prediction = ref.watch(predictionProvider);
    final goal = ref.watch(settingsProvider).value?.goal ?? Goal.track;
    final fertileToday =
        !onPeriod && (prediction?.currentWindow.contains(today) ?? false);

    final logged = [
      if (log != null)
        for (final c in Category.values)
          if (c != Category.note)
            for (final v in log.of(c)) optionLabel(c, v),
    ];

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          formatLong(today),
          style: text.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        Center(
          child: Container(
            width: 220,
            height: 220,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: onPeriod
                  ? periodColor
                  : fertileToday
                  ? fertileColor.withValues(alpha: 0.25)
                  : scheme.primaryContainer,
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.all(24),
            child: cycleDay == null
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: 172,
                      child: Text(
                        'Log your period to get started',
                        textAlign: TextAlign.center,
                        style: text.titleMedium,
                      ),
                    ),
                  )
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          onPeriod ? 'Period' : 'Cycle day',
                          style: text.titleMedium?.copyWith(
                            color: onPeriod ? Colors.white : null,
                          ),
                        ),
                        Text(
                          onPeriod
                              ? 'Day ${today.daysSince(current.start) + 1}'
                              : '$cycleDay',
                          style: text.displayMedium?.copyWith(
                            color: onPeriod ? Colors.white : null,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        if (prediction != null) ...[
          const SizedBox(height: 24),
          _PredictionCard(
            prediction: prediction,
            today: today,
            onPeriod: onPeriod,
            goal: goal,
          ),
        ],
        const SizedBox(height: 24),
        FilledButton.icon(
          icon: const Icon(Icons.edit_note),
          label: const Text('Log today'),
          onPressed: () => showDayLogSheet(context, today),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: Icon(onPeriod ? Icons.close : Icons.water_drop_outlined),
          label: Text(onPeriod ? 'Not a period day' : 'Period today'),
          onPressed: () => ref.read(periodRepositoryProvider).toggleDay(today),
        ),
        if (logged.isNotEmpty || (log?.note ?? '').isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('Logged today', style: text.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [for (final l in logged) Chip(label: Text(l))],
          ),
          if ((log?.note ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(log!.note!, style: text.bodyMedium),
            ),
        ],
      ],
    );
  }
}

class _PredictionCard extends StatelessWidget {
  const _PredictionCard({
    required this.prediction,
    required this.today,
    required this.onPeriod,
    required this.goal,
  });

  final Prediction prediction;
  final LocalDate today;
  final bool onPeriod;
  final Goal goal;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = prediction;
    final next = p.next;
    final untilNext = next.start.daysSince(today);
    final window = p.windows.firstWhere(
      (w) => !w.end.isBefore(today),
      orElse: () => p.windows.last,
    );

    final rows = <(IconData, Color, String, String?)>[
      if (!onPeriod)
        (
          Icons.water_drop_outlined,
          periodColor,
          p.lateDays > 0
              ? 'Period is ${days(p.lateDays)} late'
              : untilNext == 0
              ? 'Period may start today'
              : 'Next period in ${days(untilNext)}',
          p.lateDays > 0
              ? null
              : '${formatLong(next.start)} · ± ${days(p.spread)}',
        )
      else
        (
          Icons.water_drop_outlined,
          periodColor,
          'Next period around ${formatShort(next.start)}',
          '± ${days(p.spread)}',
        ),
      (
        Icons.spa_outlined,
        fertileColor,
        window.ovulation == today
            ? 'Ovulation day (estimate)'
            : window.contains(today)
            ? 'Fertile window'
            : 'Fertile window in ${days(window.start.daysSince(today))}',
        window.confirmed
            ? 'Ovulation ${formatShort(window.ovulation)}, from your LH test'
            : 'Ovulation expected ${formatShort(window.ovulation)}',
      ),
    ];

    final notes = [
      if (p.basedOnCycles == 0)
        'Based on your usual cycle length. Predictions improve as you log periods.'
      else
        'Based on your last ${p.basedOnCycles} cycles (average ${days(p.cycleLength)}).',
      if (p.irregular)
        'Your cycles vary quite a lot, so these dates are less certain.',
      if (goal == Goal.avoid)
        'Predictions are estimates and are not a method of contraception.',
    ];

    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (icon, color, title, subtitle) in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(icon, color: color),
                title: Text(title),
                subtitle: subtitle == null ? null : Text(subtitle),
              ),
            for (final n in notes)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(n, style: text.bodySmall),
              ),
          ],
        ),
      ),
    );
  }
}
