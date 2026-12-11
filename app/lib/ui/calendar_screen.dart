import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';
import '../data/providers.dart';
import '../domain/period_ranges.dart';
import '../domain/predictions.dart';
import 'day_log_sheet.dart';
import 'theme.dart';

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  LocalDate _month = LocalDate.today().firstOfMonth;

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final periods = ref.watch(periodsProvider).value ?? const [];
    final logged = ref.watch(monthEntryDaysProvider(_month)).value ?? const {};
    final prediction = ref.watch(predictionProvider);
    final text = Theme.of(context).textTheme;
    final lead = _month.weekday - 1; // Monday-first grid

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => setState(() => _month = _month.addMonths(-1)),
            ),
            Expanded(
              child: Text(formatMonth(_month),
                  textAlign: TextAlign.center, style: text.titleMedium),
            ),
            IconButton(
              tooltip: 'Next month',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => setState(() => _month = _month.addMonths(1)),
            ),
          ],
        ),
        Row(
          children: [
            for (final w in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
              Expanded(
                child: Text(w, textAlign: TextAlign.center, style: text.labelMedium),
              ),
          ],
        ),
        const SizedBox(height: 4),
        GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var i = 0; i < lead; i++) const SizedBox.shrink(),
            for (var d = 0; d < _month.daysInMonth; d++)
              _DayCell(
                date: _month.addDays(d),
                isPeriod: PeriodRanges.isPeriodDay(periods, _month.addDays(d)),
                predicted: prediction?.on(_month.addDays(d)) ?? DayPrediction.none,
                hasEntries: logged.contains(_month.addDays(d).epochDay),
                isToday: _month.addDays(d) == today,
                isFuture: _month.addDays(d).isAfter(today),
              ),
          ],
        ),
        const SizedBox(height: 12),
        const _Legend(),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.isPeriod,
    required this.predicted,
    required this.hasEntries,
    required this.isToday,
    required this.isFuture,
  });

  final LocalDate date;
  final bool isPeriod;
  final DayPrediction predicted;
  final bool hasEntries;
  final bool isToday;
  final bool isFuture;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Logged periods win over predictions.
    final shown = isPeriod ? DayPrediction.none : predicted;
    final fill = switch (shown) {
      _ when isPeriod => periodColor,
      DayPrediction.period => periodColor.withValues(alpha: 0.22),
      DayPrediction.fertile => fertileColor.withValues(alpha: 0.18),
      DayPrediction.ovulation => fertileColor,
      DayPrediction.none => null,
    };
    final predictionLabel = switch (shown) {
      DayPrediction.period => ', period predicted',
      DayPrediction.fertile => ', fertile window',
      DayPrediction.ovulation => ', estimated ovulation',
      DayPrediction.none => '',
    };
    final fg = isPeriod || shown == DayPrediction.ovulation
        ? Colors.white
        : isFuture && shown == DayPrediction.none
            ? scheme.onSurface.withValues(alpha: 0.38)
            : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.all(3),
      child: Semantics(
        button: !isFuture,
        label: '${formatLong(date)}${isPeriod ? ', period day' : ''}$predictionLabel'
            '${hasEntries ? ', has entries' : ''}',
        excludeSemantics: true,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: isFuture ? null : () => showDayLogSheet(context, date),
          child: Ink(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: fill,
              border: isToday ? Border.all(color: scheme.primary, width: 2) : null,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Text('${date.day}', style: TextStyle(color: fg)),
                if (hasEntries)
                  Positioned(
                    bottom: 6,
                    child: Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isPeriod || shown == DayPrediction.ovulation
                            ? Colors.white
                            : scheme.primary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget item(Widget dot, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [dot, const SizedBox(width: 6), Text(label)],
        );
    Widget circle({Color? fill, Color? border, double size = 14}) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: fill,
            border: border == null ? null : Border.all(color: border, width: 2),
          ),
        );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 20,
      runSpacing: 8,
      children: [
        item(circle(fill: periodColor), 'Period'),
        item(circle(fill: periodColor.withValues(alpha: 0.22)), 'Predicted'),
        item(circle(fill: fertileColor.withValues(alpha: 0.18)), 'Fertile'),
        item(circle(fill: fertileColor), 'Ovulation'),
        item(circle(fill: scheme.primary, size: 6), 'Logged'),
        item(circle(border: scheme.primary), 'Today'),
      ],
    );
  }
}
