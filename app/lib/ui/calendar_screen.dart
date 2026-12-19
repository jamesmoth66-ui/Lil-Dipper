import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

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

  /// Shows [month]: slides when it's close, jumps when it's far.
  void _showMonth(LocalDate month) {
    final target = _origin + (month.year - _baseMonth.year) * 12 + month.month - _baseMonth.month;
    if (target == _page) return;
    LdHaptics.select();
    if (reduceMotion(context) || (target - _page).abs() > 2) {
      _pages.jumpToPage(target);
    } else {
      _pages.animateToPage(target, duration: LdMotion.medium, curve: LdMotion.curve);
    }
  }

  void _goToday(LocalDate today) {
    _showMonth(today.firstOfMonth);
    setState(() => _selected = today);
  }

  Future<void> _pickMonth(LocalDate shown, LocalDate today) async {
    final picked = await showModalBottomSheet<LocalDate>(
      context: context,
      showDragHandle: true,
      builder: (_) => _MonthPicker(shown: shown, today: today),
    );
    if (picked != null && mounted) _showMonth(picked);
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
            IconButton(tooltip: 'Previous month', icon: const Icon(Icons.chevron_left), onPressed: () => _goMonths(-1)),
            Expanded(
              child: Center(
                child: Semantics(
                  button: true,
                  hint: 'Choose a month',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(LdRadius.chip),
                    onTap: () => _pickMonth(month, today),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: LdSpace.sm),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(child: AnimatedValueText(formatMonth(month), style: text.titleMedium)),
                            Icon(Icons.arrow_drop_down, color: scheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (month != today.firstOfMonth || (_selected != null && _selected != today))
              TextButton(onPressed: () => _goToday(today), child: const Text('Today')),
            IconButton(tooltip: 'Next month', icon: const Icon(Icons.chevron_right), onPressed: () => _goMonths(1)),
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
        LayoutBuilder(
          builder: (context, box) {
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
                  editing: _editing,
                  onTap: (d) => _tapDay(d, today),
                ),
              ),
            );
          },
        ),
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
        if (!_editing) ...[const SizedBox(height: LdSpace.sm), _DayPanel(day: selected, today: today)],
        const SizedBox(height: LdSpace.lg),
        Divider(color: scheme.outlineVariant),
        const SizedBox(height: LdSpace.sm),
        _Legend(fertility: ref.watch(settingsProvider).value?.pillPack == null),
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
    required this.editing,
    required this.onTap,
  });

  final bool editing;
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
          Builder(
            builder: (context) {
              final d = month.addDays(i);
              final kind = dayKindOf(d, periods, prediction, today: today);
              final hasLog = logged.contains(d.epochDay);
              final future = d.isAfter(today);
              final k = dayKindLabel(kind);
              return SizedBox.square(
                dimension: cell,
                child: Semantics(
                  // In edit mode future days can't be marked, so they aren't buttons.
                  button: !(editing && future),
                  selected: d == selected,
                  label:
                      '${formatLong(d)}${k.isEmpty ? '' : ', $k'}'
                      '${hasLog ? ', has entries' : ''}${d == today ? ', today' : ''}',
                  hint: editing && !future ? 'Double tap to mark or unmark as a period day' : null,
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
            },
          ),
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
    final kind = dayKindOf(day, periods, prediction, today: today);
    final cycleDay = future ? null : PeriodRanges.cycleDay(periods, day);
    final settings = ref.watch(settingsProvider).value;
    final entries = [
      if (log != null)
        for (final c in Category.values)
          // Temperature waits for settings, or °C shows before °F.
          if (c != Category.note && (c != Category.temperature || settings != null))
            for (final v in log.of(c))
              if (optionLabel(c, v, fahrenheit: settings?.fahrenheit ?? false, tags: settings?.tagLabels ?? const {})
                  case final l when l.isNotEmpty)
                l,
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
      // The default layout centres the card at its content's width; keep it
      // full width, lined up with the grid above.
      layoutBuilder: (current, previous) =>
          Stack(alignment: Alignment.topLeft, fit: StackFit.passthrough, children: [...previous, ?current]),
      child: Card.outlined(
        key: ValueKey(day),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(LdSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                day == today ? 'Today' : formatLong(day),
                style: LdType.title(scheme.onSurface).copyWith(fontSize: 18),
              ),
              if (status.isNotEmpty) ...[
                const SizedBox(height: LdSpace.xs),
                Text(status, style: LdType.body(scheme.onSurfaceVariant).copyWith(fontSize: 14)),
              ],
              const SizedBox(height: LdSpace.md),
              if (future)
                Text(
                  'Future days show estimates only.',
                  style: LdType.body(scheme.onSurfaceVariant).copyWith(fontSize: 14),
                )
              else if (log == null)
                const SizedBox(height: 20)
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
  const _Legend({required this.fertility});

  /// False on the pill, where fertile and ovulation marks are not shown.
  final bool fertility;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    Widget item(DayKind kind, String label, {bool today = false, bool log = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: DayMark(kind: kind, label: '', isToday: today, hasLog: log, size: 16),
        ),
        const SizedBox(width: 4),
        Text(label, style: style),
      ],
    );
    final items = [
      item(DayKind.period, 'Period'),
      item(DayKind.predictedPeriod, 'Predicted'),
      if (fertility) ...[item(DayKind.fertile, 'Fertile'), item(DayKind.ovulation, 'Ovulation')],
      item(DayKind.none, 'Logged', log: true),
      item(DayKind.none, 'Today', today: true),
    ];
    // One line, shrunk a little on narrow phones. With large text it wraps
    // instead, so the words never get smaller than the user asked for.
    if (MediaQuery.textScalerOf(context).scale(1) > 1.15) {
      return Wrap(alignment: WrapAlignment.center, spacing: 16, runSpacing: 8, children: items);
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, w) in items.indexed) ...[if (i > 0) const SizedBox(width: 12), w],
        ],
      ),
    );
  }
}

/// Year stepper plus a grid of months; months with a recorded period carry
/// a dot (and say so to screen readers).
class _MonthPicker extends ConsumerStatefulWidget {
  const _MonthPicker({required this.shown, required this.today});
  final LocalDate shown;
  final LocalDate today;

  @override
  ConsumerState<_MonthPicker> createState() => _MonthPickerState();
}

class _MonthPickerState extends ConsumerState<_MonthPicker> {
  late int _year = widget.shown.year;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final periods = ref.watch(periodsProvider).value ?? const [];
    final withPeriod = <int>{
      for (final p in periods)
        for (var m = p.start.firstOfMonth; !m.isAfter(p.end); m = m.addMonths(1)) m.year * 12 + m.month,
    };
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(LdSpace.lg, 0, LdSpace.lg, LdSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous year',
                  onPressed: () => setState(() => _year--),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text('$_year', textAlign: TextAlign.center, style: text.titleLarge),
                ),
                IconButton(
                  tooltip: 'Next year',
                  onPressed: _year >= widget.today.year + 1 ? null : () => setState(() => _year++),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: LdSpace.sm),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 4,
              childAspectRatio: 1.6,
              mainAxisSpacing: LdSpace.sm,
              crossAxisSpacing: LdSpace.sm,
              children: [
                for (var m = 1; m <= 12; m++)
                  Builder(
                    builder: (context) {
                      final date = LocalDate(_year, m, 1);
                      final isShown = date == widget.shown.firstOfMonth;
                      final isThisMonth = date == widget.today.firstOfMonth;
                      final hasPeriod = withPeriod.contains(_year * 12 + m);
                      final name = DateFormat.MMM().format(date.toDateTime());
                      return Semantics(
                        selected: isShown,
                        label:
                            '${DateFormat.MMMM().format(date.toDateTime())} $_year'
                            '${hasPeriod ? ', period recorded' : ''}${isThisMonth ? ', this month' : ''}',
                        excludeSemantics: true,
                        button: true,
                        child: Material(
                          color: isShown ? scheme.primaryContainer : Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(LdRadius.chip),
                            side: isThisMonth ? BorderSide(color: scheme.primary, width: 1.5) : BorderSide.none,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(LdRadius.chip),
                            onTap: () => Navigator.pop(context, date),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  name,
                                  style: text.titleSmall?.copyWith(color: isShown ? scheme.onPrimaryContainer : null),
                                ),
                                const SizedBox(height: 3),
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: hasPeriod ? LdColors.period : Colors.transparent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
