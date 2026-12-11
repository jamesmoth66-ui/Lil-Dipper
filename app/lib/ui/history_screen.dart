import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';
import '../data/providers.dart';
import '../domain/period_ranges.dart';
import 'theme.dart';

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final periods = PeriodRanges.sorted(ref.watch(periodsProvider).value ?? const []);
    final text = Theme.of(context).textTheme;
    if (periods.isEmpty) {
      return const Center(child: Text('No periods logged yet'));
    }

    final cycles = PeriodRanges.cycleLengths(periods);
    String avg(Iterable<int> xs) =>
        xs.isEmpty ? '–' : days((xs.reduce((a, b) => a + b) / xs.length).round());
    final today = LocalDate.today();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(child: _Stat(label: 'Average cycle', value: avg(cycles))),
            const SizedBox(width: 12),
            Expanded(
              child: _Stat(
                label: 'Average period',
                value: avg(periods.map((p) => p.lengthDays)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Periods', style: text.titleSmall),
        for (var i = periods.length - 1; i >= 0; i--)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.water_drop, color: periodColor),
            title: Text(periods[i].lengthDays == 1
                ? '${formatShort(periods[i].start)} ${periods[i].start.year}'
                : '${formatShort(periods[i].start)} – ${formatShort(periods[i].end)}'
                    ' ${periods[i].start.year}'),
            subtitle: Text(
              'Period ${days(periods[i].lengthDays)} · '
              '${i < cycles.length ? 'Cycle ${days(cycles[i])}' : 'Current cycle: day ${today.daysSince(periods[i].start) + 1}'}',
            ),
          ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card.filled(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: text.labelMedium),
            const SizedBox(height: 4),
            Text(value, style: text.headlineSmall),
          ],
        ),
      ),
    );
  }
}
