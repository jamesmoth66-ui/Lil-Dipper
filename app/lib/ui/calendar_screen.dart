import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';
import '../data/providers.dart';
import '../domain/categories.dart';
import '../domain/period_ranges.dart';
import 'day_log_sheet.dart';
import 'design/day_mark.dart';
import 'design/motion.dart';
import 'design/tokens.dart';
import 'theme.dart';

/// Month calendar: swipe between months, tap a day to see what was logged
/// and what is predicted, or switch to "Edit period" to mark several days.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  static const _origin = 1200; // page index of the month shown first
  late final LocalDate _baseMonth = LocalDate.today().firstOfMonth;
  final _pages = PageController(initialPage: _origin);
  int _page = _origin;
  LocalDate? _selected;
  bool _editing = false;

  LocalDate _monthAt(int page) => _baseMonth.addMonths(page - _origin);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _goMonths(int delta) {
    LdHaptics.select();
    if (reduceMotion(context)) {
      _pages.jumpToPage(_page + delta);
    } else {
      _pages.animateToPage(_page + delta, duration: LdMotion.medium, curve: LdMotion.curve);
    }
  }

  Future<void> _tapDay(LocalDate d, LocalDate today) async {
    if (_editing) {
      if (d.isAfter(today)) return;
      LdHaptics.confirm();
      await ref.read(periodRepositoryProvider).toggleDay(d);
      return;
    }
    LdHaptics.select();
    setState(() => _selected = d);
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final month = _monthAt(_page);
    final selected = _selected ?? today;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, LdSpace.xl),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => _goMonths(-1),
            ),
            Expanded(
              child: AnimatedValueText(formatMonth(month), textAlign: TextAlign.center, style: text.titleMedium),
            ),
            IconButton(
              tooltip: 'Next month',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => _goMonths(1),
            ),
          ],
        ),
        Row(
          children: [
            for (final w in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
              Expanded(child: Text(w, textAlign: TextAlign.center, style: text.labelMedium)),
          ],
        ),
        const SizedBox(height: 4),
        LayoutBuilder(builder: (context, box) {
          // Six rows always fit, so the page height never jumps.
          final cell = box.maxWidth / 7;
          return SizedBox(
            height: cell * 6,
            child: PageView.builder(
              controller: _pages,
              onPageChanged: (p) => setState(() => _page = p),
              itemBuilder: (context, page) => _MonthGrid(
                month: _monthAt(page),
                today: today,
                selected: _editing ? null : selected,
                cell: cell,
                onTap: (d) => _tapDay(d, today),
              ),
            ),
          );
        }),
        const SizedBox(height: LdSpace.sm),
        AnimatedSwitcher(
          duration: LdMotion.of(context, LdMotion.medium),
          child: _editing
              ? _EditBar(key: const ValueKey('edit'), onDone: () => setState(() => _editing = false))
              : Align(
                  key: const ValueKey('view'),
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () {
                      LdHaptics.select();
                      setState(() => _editing = true);
                    },
                    icon: const Icon(Icons.edit_calendar_outlined),
                    label: const Text('Edit period days'),
                  ),
                ),
        ),
        if (!_editing) ...[
          const SizedBox(height: LdSpace.sm),
          _DayPanel(day: selected, today: today),
        ],
        const SizedBox(height: LdSpace.lg),
        Divider(color: scheme.outlineVariant),
        const SizedBox(height: LdSpace.sm),
        const _Legend(),
      ],
    );
  }
}

class _MonthGrid extends ConsumerWidget {
  const _MonthGrid({
    required this.month,
    required this.today,
    required this.selected,
    required this.cell,
    required this.onTap,
  });

  final LocalDate month;
  final LocalDate today;
  final LocalDate? selected;
  final double cell;
  final ValueChanged<LocalDate> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final periods = ref.watch(periodsProvider).value ?? const [];
    final logged = ref.watch(monthEntryDaysProvider(month)).value ?? const {};
    final prediction = ref.watch(predictionProvider);
    final lead = month.weekday - 1; // Monday-first grid
    final markSize = (cell - 6).clamp(28.0, 48.0);

    return Wrap(
      children: [
        for (var i = 0; i < lead; i++) SizedBox.square(dimension: cell),
        for (var i = 0; i < month.daysInMonth; i++)
          Builder(builder: (context) {
            final d = month.addDays(i);
            final kind = dayKindOf(d, periods, prediction);
            final hasLog = logged.contains(d.epochDay);
            final future = d.isAfter(today);
            final k = dayKindLabel(kind);
            return SizedBox.square(
              dimension: cell,
              child: Semantics(
                button: true,
                selected: d == selected,
                label: '${formatLong(d)}${k.isEmpty ? '' : ', $k'}'
                    '${hasLog ? ', has entries' : ''}${d == today ? ', today' : ''}',
                excludeSemantics: true,
                child: PressScale(
                  scale: 0.9,
                  child: InkResponse(
                    radius: cell / 2,
                    onTap: () => onTap(d),
                    child: Center(
                      child: DayMark(
                        kind: kind,
                        label: '${d.day}',
                        isToday: d == today,
                        hasLog: hasLog,
                        dimmed: future,
                        selected: d == selected,
                        size: markSize,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _EditBar extends StatelessWidget {
  const _EditBar({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(LdSpace.lg, LdSpace.sm, LdSpace.sm, LdSpace.sm),
      decoration: BoxDecoration(
        color: Color.alphaBlend(LdColors.period.withValues(alpha: 0.12), scheme.surface),
        borderRadius: BorderRadius.circular(LdRadius.chip),
      ),
      child: Row(
        children: [
          const Icon(Icons.touch_app_outlined, color: LdColors.period),
          const SizedBox(width: LdSpace.sm),
          const Expanded(child: Text('Tap days to mark or unmark your period.')),
          FilledButton(onPressed: onDone, child: const Text('Done')),
        ],
      ),
    );
  }
}

/// What the selected day holds: its marks, what was logged, and actions.
class _DayPanel extends ConsumerWidget {
  const _DayPanel({required this.day, required this.today});
  final LocalDate day;
  final LocalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final periods = ref.watch(periodsProvider).value ?? const [];
    final prediction = ref.watch(predictionProvider);
    final log = ref.watch(dayLogProvider(day)).value;
    final scheme = Theme.of(context).colorScheme;
    final future = day.isAfter(today);
    final kind = dayKindOf(day, periods, prediction);
    final cycleDay = future ? null : PeriodRanges.cycleDay(periods, day);
    final entries = [
      if (log != null)
        for (final c in Category.values)
          if (c != Category.note)
            for (final v in log.of(c)) optionLabel(c, v),
    ];
    final note = log?.note ?? '';

    final status = [
      if (cycleDay != null) 'Cycle day $cycleDay',
      switch (kind) {
        DayKind.period => 'Period',
        DayKind.predictedPeriod => 'Period predicted · Estimated',
        DayKind.fertile => 'Fertile window · Estimated',
        DayKind.ovulation => 'Ovulation · Estimated',
        DayKind.none => '',
      },
    ].where((s) => s.isNotEmpty).join(' · ');

    return AnimatedSwitcher(
      duration: LdMotion.of(context, LdMotion.medium),
      transitionBuilder: (child, anim) => FadeTransition(opacity: anim, child: child),
      child: Card.outlined(
        key: ValueKey(day),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(LdSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(day == today ? 'Today' : formatLong(day), style: LdType.title(scheme.onSurface).copyWith(fontSize: 18)),
              if (status.isNotEmpty) ...[
                const SizedBox(height: LdSpace.xs),
                Text(status, style: LdType.body(scheme.onSurfaceVariant).copyWith(fontSize: 14)),
              ],
              const SizedBox(height: LdSpace.md),
              if (future)
                Text('Future days show estimates only.', style: LdType.body(scheme.onSurfaceVariant).copyWith(fontSize: 14))
              else if (entries.isEmpty && note.isEmpty)
                Text('Nothing logged.', style: LdType.body(scheme.onSurfaceVariant).copyWith(fontSize: 14))
              else ...[
                Wrap(
                  spacing: LdSpace.xs,
                  runSpacing: LdSpace.xs,
                  children: [for (final e in entries) Chip(label: Text(e), visualDensity: VisualDensity.compact)],
                ),
                if (note.isNotEmpty) ...[
                  const SizedBox(height: LdSpace.sm),
                  Text(note, style: LdType.body(scheme.onSurface).copyWith(fontStyle: FontStyle.italic)),
                ],
              ],
              if (!future) ...[
                const SizedBox(height: LdSpace.md),
                Wrap(
                  spacing: LdSpace.sm,
                  runSpacing: LdSpace.sm,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () {
                        LdHaptics.select();
                        showDayLogSheet(context, day);
                      },
                      icon: const Icon(Icons.edit_note),
                      label: Text(entries.isEmpty && note.isEmpty ? 'Log this day' : 'Edit'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        LdHaptics.confirm();
                        await ref.read(periodRepositoryProvider).toggleDay(day);
                      },
                      icon: Icon(kind == DayKind.period ? Icons.close : Icons.water_drop_outlined),
                      label: Text(kind == DayKind.period ? 'Not a period day' : 'Period day'),
                    ),
                  ],
                ),
              ],
            ],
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
    Widget item(DayKind kind, String label, {bool today = false, bool log = false}) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(child: DayMark(kind: kind, label: '', isToday: today, hasLog: log, size: 22)),
            const SizedBox(width: 6),
            Text(label),
          ],
        );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 16,
      runSpacing: 8,
      children: [
        item(DayKind.period, 'Period'),
        item(DayKind.predictedPeriod, 'Predicted'),
        item(DayKind.fertile, 'Fertile'),
        item(DayKind.ovulation, 'Ovulation'),
        item(DayKind.none, 'Logged', log: true),
        item(DayKind.none, 'Today', today: true),
      ],
    );
  }
}
