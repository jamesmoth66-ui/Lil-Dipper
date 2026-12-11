import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';
import '../data/providers.dart';
import '../domain/categories.dart';
import '../domain/period_ranges.dart';
import 'day_log_sheet.dart';
import 'theme.dart';

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = LocalDate.today();
    final periods = ref.watch(periodsProvider).value ?? const [];
    final log = ref.watch(dayLogProvider(today)).value;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    final cycleDay = PeriodRanges.cycleDay(periods, today);
    final current = PeriodRanges.latestStartedBy(periods, today);
    final onPeriod = current != null && current.contains(today);

    final logged = [
      if (log != null)
        for (final c in Category.values)
          if (c != Category.note)
            for (final v in log.of(c)) optionLabel(c, v),
    ];

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(formatLong(today), style: text.titleMedium, textAlign: TextAlign.center),
        const SizedBox(height: 24),
        Center(
          child: Container(
            width: 220,
            height: 220,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: onPeriod ? periodColor : scheme.primaryContainer,
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.all(24),
            child: cycleDay == null
                ? Text('Log your period to get started',
                    textAlign: TextAlign.center, style: text.titleMedium)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(onPeriod ? 'Period' : 'Cycle day',
                          style: text.titleMedium?.copyWith(
                              color: onPeriod ? Colors.white : null)),
                      Text(
                        onPeriod ? 'Day ${today.daysSince(current.start) + 1}' : '$cycleDay',
                        style: text.displayMedium?.copyWith(
                            color: onPeriod ? Colors.white : null),
                      ),
                    ],
                  ),
          ),
        ),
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
