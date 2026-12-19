import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb, listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';
import '../data/providers.dart';
import '../domain/categories.dart';
import '../domain/insights.dart';
import '../domain/report.dart';
import '../services/file_share.dart';
import 'design/motion.dart';
import 'design/tokens.dart';
import 'theme.dart';

/// Cycle history, how regular cycles are, and what tends to show up when.
class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});

  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  bool _showAll = false;
  Category? _filter;
  int? _open;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final periodsAsync = ref.watch(periodsProvider);
    // Nothing until periods load, so the empty state doesn't flash.
    if (!periodsAsync.hasValue) {
      return periodsAsync.hasError
          ? const Center(
              child: Padding(padding: EdgeInsets.all(LdSpace.xl), child: Text("Couldn't load your periods.")),
            )
          : const SizedBox.shrink();
    }
    final periods = periodsAsync.value!;
    final today = ref.watch(todayProvider);
    if (periods.isEmpty) return const _Empty();

    final history = cycleHistory(periods, today);
    final allLengths = [for (final c in history) ?c.lengthDays];
    final lengths = [
      for (final l in allLengths)
        if (l <= longCycleDays) l,
    ];
    final leftOut = allLengths.length - lengths.length;
    final avgCycle = lengths.isEmpty ? null : (lengths.reduce((a, b) => a + b) / lengths.length).round();
    final periodLengths = finishedPeriodLengths(history);
    final avgPeriod = periodLengths.isEmpty
        ? null
        : (periodLengths.reduce((a, b) => a + b) / periodLengths.length).round();
    final reg = regularity(lengths);
    final expected = ref.watch(predictionProvider)?.cycleLength ?? avgCycle ?? 28;
    final logs = ref.watch(recentLogsProvider).value ?? const {};
    final patterns = logPatterns(periods, logs, tags: ref.watch(settingsProvider).value?.tagLabels ?? const {});
    final shown = [
      for (final p in patterns)
        if (_filter == null || p.category == _filter) p,
    ];

    final newestFirst = history.reversed.toList();
    final rows = _showAll ? newestFirst : newestFirst.take(6).toList();
    // Long cycles run off the end rather than squash every other bar.
    final scaleMax = math.max(
      40,
      math.min(
        longCycleDays,
        [for (final c in history) c.lengthDays ?? math.max(c.daysSoFar, expected)].reduce(math.max),
      ),
    );

    Widget section(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(0, LdSpace.xl, 0, LdSpace.sm),
      child: Semantics(header: true, child: Text(t, style: LdType.label(scheme.onSurfaceVariant))),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(LdSpace.lg, LdSpace.sm, LdSpace.lg, LdSpace.xxl),
      children: [
        FadeIn(
          child: Row(
            children: [
              Expanded(
                child: _Stat(
                  label: 'Average cycle',
                  value: avgCycle == null ? '–' : days(avgCycle),
                  hint: avgCycle == null
                      ? (leftOut > 0 ? 'Long cycles are left out' : 'Shows after your second period')
                      : 'From ${lengths.length} ${lengths.length == 1 ? 'cycle' : 'cycles'}'
                            '${leftOut > 0 ? ' · $leftOut over $longCycleDays days left out' : ''}',
                ),
              ),
              const SizedBox(width: LdSpace.md),
              Expanded(
                child: _Stat(
                  label: 'Average period',
                  value: avgPeriod == null ? '–' : days(avgPeriod),
                  hint: avgPeriod == null
                      ? 'Shows once your first period ends'
                      : 'From ${periodLengths.length} ${periodLengths.length == 1 ? 'period' : 'periods'}',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: LdSpace.md),
        _RegularityCard(reg: reg, count: math.min(6, lengths.length)),
        section('CYCLE HISTORY'),
        _HistoryLegend(avg: avgCycle),
        const SizedBox(height: LdSpace.sm),
        for (final (i, c) in rows.indexed)
          _CycleRow(
            key: ValueKey(c.start.epochDay),
            cycle: c,
            scaleMax: scaleMax,
            avg: avgCycle,
            expected: expected,
            open: _open == c.start.epochDay,
            first: i == 0,
            onTap: () {
              LdHaptics.select();
              setState(() => _open = _open == c.start.epochDay ? null : c.start.epochDay);
            },
          ),
        if (newestFirst.length > 6)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _showAll = !_showAll),
              icon: Icon(_showAll ? Icons.expand_less : Icons.expand_more),
              label: Text(_showAll ? 'Show fewer' : 'Show all ${newestFirst.length} cycles'),
            ),
          ),
        section('PATTERNS'),
        if (patterns.isEmpty)
          const _PatternsEmpty()
        else ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (c, l) in [
                  (null, 'All'),
                  (Category.symptom, 'Symptoms'),
                  (Category.mood, 'Mood'),
                  (Category.feeling, 'Day feel'),
                  if (patterns.any((p) => p.category == Category.tag)) (Category.tag, 'My tags'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: LdSpace.sm),
                    child: ChoiceChip(
                      label: Text(l),
                      selected: _filter == c,
                      onSelected: (_) {
                        LdHaptics.select();
                        setState(() => _filter = c);
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: LdSpace.md),
          if (shown.isEmpty)
            Text('Nothing here yet.', style: LdType.body(scheme.onSurfaceVariant))
          else
            for (final p in shown.take(8)) _PatternRow(pattern: p, days: math.min(40, math.max(expected, 28))),
          const SizedBox(height: LdSpace.sm),
          Text(
            'Based on what you logged. Patterns are a guide, not a diagnosis.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
        ...() {
          // Temperature: this cycle and the one before, by cycle day.
          List<(int, double)> temps(CycleRecord c) {
            final end = c.lengthDays ?? c.daysSoFar;
            return [
              for (var d = 0; d < end; d++)
                if (double.tryParse(logs[c.start.epochDay + d]?[Category.temperature]?.firstOrNull ?? '') case final t?)
                  (d + 1, t),
            ];
          }

          final now = temps(history.last);
          final before = history.length > 1 ? temps(history[history.length - 2]) : const <(int, double)>[];
          // Waits for settings, so the axis doesn't flip from °C to °F.
          final f = ref.watch(settingsProvider).value?.fahrenheit;
          if ((now.isEmpty && before.isEmpty) || f == null) return const <Widget>[];
          return [section('TEMPERATURE'), _TemperatureChart(current: now, previous: before, fahrenheit: f)];
        }(),
        section('FOR APPOINTMENTS'),
        Card.filled(
          margin: EdgeInsets.zero,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: LdSpace.lg, vertical: LdSpace.xs),
            leading: Icon(Icons.description_outlined, color: scheme.primary),
            title: const Text('Cycle summary'),
            subtitle: const Text('A plain summary to show a doctor or nurse'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              LdHaptics.select();
              final report = cycleReport(
                periods: periods,
                today: today,
                prediction: ref.read(predictionProvider),
                patterns: patterns,
                date: (d) => DateFormat.yMMMd().format(d.toDateTime()),
              );
              showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => _ReportSheet(report: report, today: today),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(LdSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.insights_outlined, size: 48, color: scheme.primary),
            const SizedBox(height: LdSpace.lg),
            Text('No periods logged yet', style: LdType.title(scheme.onSurface), textAlign: TextAlign.center),
            const SizedBox(height: LdSpace.sm),
            Text(
              'Log a period on Today or in Calendar. Your cycle history, averages and patterns will grow here.',
              style: LdType.body(scheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.hint});
  final String label;
  final String value;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(LdSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: text.labelMedium),
            const SizedBox(height: LdSpace.xs),
            AnimatedValueText(value, style: text.headlineSmall!),
            const SizedBox(height: LdSpace.xs),
            Text(hint, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _RegularityCard extends StatelessWidget {
  const _RegularityCard({required this.reg, required this.count});
  final Regularity reg;
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, title, body) = switch (reg.level) {
      RegularityLevel.unknown => (
        Icons.hourglass_empty,
        'Regularity',
        'Log three full cycles to see how much yours vary.',
      ),
      RegularityLevel.regular => (
        Icons.check_circle_outline,
        'Your cycles are regular',
        'Your last $count cycles were ${reg.min}–${reg.max} days long.',
      ),
      RegularityLevel.somewhat => (
        Icons.swap_horiz,
        'Your cycles vary a little',
        'Your last $count cycles were ${reg.min}–${reg.max} days long. Some people find stress, travel or sleep changes shift their cycle.',
      ),
      RegularityLevel.varies => (
        Icons.waves,
        'Your cycles vary a lot',
        'Your last $count cycles were ${reg.min}–${reg.max} days long, so estimates are wider. If this is new for you, a doctor or nurse can help.',
      ),
    };
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(LdSpace.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: scheme.primary),
            const SizedBox(width: LdSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: LdSpace.xs),
                  Text(body, style: LdType.body(scheme.onSurfaceVariant).copyWith(fontSize: 14)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryLegend extends StatelessWidget {
  const _HistoryLegend({required this.avg});
  final int? avg;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    Widget swatch(Color c, String l, {bool line = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: line ? 2 : 12,
          height: 12,
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(line ? 1 : 3)),
        ),
        const SizedBox(width: LdSpace.xs),
        Text(l, style: style),
      ],
    );
    return ExcludeSemantics(
      child: Wrap(
        spacing: LdSpace.lg,
        runSpacing: LdSpace.xs,
        children: [
          swatch(LdColors.period, 'Period'),
          swatch(_cycleFill(scheme), 'Cycle'),
          if (avg != null) swatch(scheme.onSurfaceVariant, 'Average', line: true),
        ],
      ),
    );
  }
}

Color _cycleFill(ColorScheme s) =>
    s.brightness == Brightness.dark ? LdColors.sage.withValues(alpha: 0.45) : LdColors.sage.withValues(alpha: 0.55);

class _CycleRow extends StatelessWidget {
  const _CycleRow({
    super.key,
    required this.cycle,
    required this.scaleMax,
    required this.avg,
    required this.expected,
    required this.open,
    required this.first,
    required this.onTap,
  });

  final CycleRecord cycle;
  final int scaleMax;
  final int? avg;
  final int expected;
  final bool open;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final c = cycle;
    final len = c.lengthDays;
    final end = len == null ? null : c.start.addDays(len - 1);
    final value = len == null ? 'Day ${c.daysSoFar}' : days(len);
    final diff = len != null && avg != null ? len - avg! : null;
    final semantics = len == null
        ? 'Current cycle from ${formatShort(c.start)}: day ${c.daysSoFar}, period ${days(c.periodDays)}'
        : 'Cycle from ${formatShort(c.start)} ${c.start.year}: ${days(len)}, period ${days(c.periodDays)}';

    return Semantics(
      button: true,
      expanded: open,
      label: semantics,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(LdRadius.chip),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: LdSpace.sm, horizontal: LdSpace.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(
                      formatShort(c.start),
                      style: text.bodyMedium?.copyWith(fontWeight: first ? FontWeight.w600 : null),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Expanded(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: reduceMotion(context) ? 1 : 0, end: 1),
                      duration: LdMotion.of(context, LdMotion.slow),
                      curve: LdMotion.curve,
                      builder: (context, t, _) => CustomPaint(
                        size: const Size.fromHeight(18),
                        painter: _CycleBarPainter(
                          length: len ?? c.daysSoFar,
                          projected: len == null ? math.max(expected, c.daysSoFar) : null,
                          period: c.periodDays,
                          scaleMax: scaleMax,
                          avg: avg,
                          progress: t,
                          fill: _cycleFill(scheme),
                          ink: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 64,
                    child: Text(
                      value,
                      textAlign: TextAlign.right,
                      style: text.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ),
                ],
              ),
              LdAnimatedSize(
                child: !open
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(left: 64, top: LdSpace.xs),
                        child: Text(
                          [
                            'Period ${formatShort(c.start)}–${formatShort(c.start.addDays(c.periodDays - 1))} (${days(c.periodDays)})',
                            if (end != null) 'Cycle ended ${formatShort(end)} ${end.year}',
                            if (len == null) 'In progress · next period estimated around day $expected',
                            if (len != null && len > longCycleDays) 'Over $longCycleDays days, so left out of averages',
                            if (diff != null && len! <= longCycleDays)
                              diff == 0
                                  ? 'Same as your average'
                                  : '${days(diff.abs())} ${diff > 0 ? 'longer' : 'shorter'} than your average',
                          ].join('\n'),
                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.5),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CycleBarPainter extends CustomPainter {
  _CycleBarPainter({
    required this.length,
    required this.projected,
    required this.period,
    required this.scaleMax,
    required this.avg,
    required this.progress,
    required this.fill,
    required this.ink,
  });

  final int length;
  final int? projected;
  final int period;
  final int scaleMax;
  final int? avg;
  final double progress;
  final Color fill;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final unit = (size.width - 8) / scaleMax;
    final h = size.height * 0.62;
    final top = (size.height - h) / 2;
    final r = Radius.circular(h / 2);
    final x0 = 4.0;

    if (projected != null && projected! > length) {
      final ghost = RRect.fromLTRBR(x0, top, x0 + projected! * unit * progress, top + h, r);
      final paint = Paint()
        ..color = fill.withValues(alpha: fill.a * 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      _dashedRRect(canvas, ghost, paint);
    }
    canvas.drawRRect(RRect.fromLTRBR(x0, top, x0 + length * unit * progress, top + h, r), Paint()..color = fill);
    canvas.drawRRect(
      RRect.fromLTRBR(x0, top, x0 + math.min(period, length) * unit * progress, top + h, r),
      Paint()..color = LdColors.period,
    );
    if (avg != null) {
      final ax = x0 + avg! * unit;
      canvas.drawLine(
        Offset(ax, 0),
        Offset(ax, size.height),
        Paint()
          ..color = ink.withValues(alpha: 0.7)
          ..strokeWidth = 1.5,
      );
    }
  }

  void _dashedRRect(Canvas canvas, RRect rr, Paint p) {
    final path = Path()..addRRect(rr);
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, math.min(d + 4, m.length)), p);
      }
    }
  }

  @override
  bool shouldRepaint(_CycleBarPainter o) =>
      o.length != length ||
      o.projected != projected ||
      o.period != period ||
      o.scaleMax != scaleMax ||
      o.avg != avg ||
      o.progress != progress ||
      o.fill != fill ||
      o.ink != ink;
}

class _PatternsEmpty extends StatelessWidget {
  const _PatternsEmpty();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(LdSpace.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.auto_graph, color: scheme.primary),
            const SizedBox(width: LdSpace.md),
            Expanded(
              child: Text(
                'Log symptoms, moods or how the day feels across two cycles, and the days they tend to show up will appear here.',
                style: LdType.body(scheme.onSurfaceVariant).copyWith(fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PatternRow extends StatelessWidget {
  const _PatternRow({required this.pattern, required this.days});
  final LogPattern pattern;
  final int days;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final p = pattern;
    final when = p.peakFrom == p.peakTo ? 'day ${p.peakFrom}' : 'days ${p.peakFrom}–${p.peakTo}';
    final kind = switch (p.category) {
      Category.mood => 'Mood',
      Category.feeling => 'Day feel',
      Category.tag => 'Tag',
      _ => 'Symptom',
    };
    final summary = 'Most often on $when · ${p.cyclesWith} of ${p.cycles} cycles';
    return Semantics(
      label: '$kind ${p.label}. $summary',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: LdSpace.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(child: Text(p.label, style: text.titleSmall)),
                const SizedBox(width: LdSpace.sm),
                Text(kind.toUpperCase(), style: LdType.label(scheme.onSurfaceVariant).copyWith(fontSize: 10)),
              ],
            ),
            const SizedBox(height: 2),
            Text(summary, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: LdSpace.xs),
            CustomPaint(
              size: const Size.fromHeight(22),
              painter: _HeatStripPainter(
                counts: p.byCycleDay.take(days).toList(),
                color: switch (p.category) {
                  Category.mood => LdColors.lavender,
                  Category.feeling => LdColors.riverSlate,
                  _ => LdColors.amber,
                },
                empty: scheme.onSurface.withValues(alpha: 0.07),
                ink: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One cell per cycle day, darker where it was logged more often; ticks
/// mark days 1, 7, 14, 21, 28.
class _HeatStripPainter extends CustomPainter {
  _HeatStripPainter({required this.counts, required this.color, required this.empty, required this.ink});
  final List<int> counts;
  final Color color;
  final Color empty;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    if (counts.isEmpty) return;
    final maxC = counts.reduce(math.max).clamp(1, 1 << 30);
    final cell = size.width / counts.length;
    const barH = 12.0;
    for (var i = 0; i < counts.length; i++) {
      final c = counts[i];
      final paint = Paint()..color = c == 0 ? empty : Color.lerp(color.withValues(alpha: 0.25), color, c / maxC)!;
      canvas.drawRRect(
        RRect.fromLTRBR(i * cell + 0.75, 0, (i + 1) * cell - 0.75, barH, const Radius.circular(2)),
        paint,
      );
    }
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (final d in [1, 7, 14, 21, 28, 35]) {
      if (d > counts.length) break;
      tp.text = TextSpan(
        text: '$d',
        style: TextStyle(fontSize: 9, color: ink),
      );
      tp.layout();
      final x = ((d - 0.5) * cell - tp.width / 2).clamp(0.0, size.width - tp.width);
      tp.paint(canvas, Offset(x, barH + 1));
    }
  }

  @override
  bool shouldRepaint(_HeatStripPainter o) =>
      o.color != color || o.empty != empty || o.ink != ink || !_same(o.counts, counts);

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Preview of the cycle summary with Copy and Share. Nothing leaves the
/// device unless you choose where to send it.
class _ReportSheet extends StatelessWidget {
  const _ReportSheet({required this.report, required this.today});
  final String report;
  final LocalDate today;

  Future<void> _share(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final bytes = Uint8List.fromList(utf8.encode(report));
    final name = 'lil-dipper-summary-$today.txt';
    try {
      // Web: the share sheet (Save to Files, Mail, AirDrop on iPhone).
      if (kIsWeb && await shareFile(bytes, name, 'text/plain')) {
        nav.pop();
        return;
      }
      final saved = await FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: 'text/plain');
      if (saved != null) {
        nav.pop();
        messenger.showSnackBar(const SnackBar(content: Text('Summary saved')));
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not share: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(LdSpace.lg, 0, LdSpace.lg, LdSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Cycle summary', style: LdType.title(scheme.onSurface)),
            const SizedBox(height: LdSpace.xs),
            Text(
              'Check it reads right, then copy it or share it. It is only sent where you choose.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: LdSpace.md),
            Flexible(
              child: Container(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(LdRadius.chip),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(LdSpace.lg),
                  child: SelectableText(report, style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5)),
                ),
              ),
            ),
            const SizedBox(height: LdSpace.md),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      await Clipboard.setData(ClipboardData(text: report));
                      LdHaptics.confirm();
                      messenger.showSnackBar(const SnackBar(content: Text('Summary copied')));
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy'),
                  ),
                ),
                const SizedBox(width: LdSpace.md),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _share(context),
                    icon: const Icon(Icons.ios_share),
                    label: const Text('Share'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TemperatureChart extends StatelessWidget {
  const _TemperatureChart({required this.current, required this.previous, required this.fahrenheit});
  final List<(int, double)> current;
  final List<(int, double)> previous;
  final bool fahrenheit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final all = [...current, ...previous].map((p) => p.$2);
    final lo = all.reduce(math.min), hi = all.reduce(math.max);
    String t(double c) => formatTemperature(c, fahrenheit: fahrenheit);
    final cLo = current.isEmpty ? 0.0 : current.map((p) => p.$2).reduce(math.min);
    final cHi = current.isEmpty ? 0.0 : current.map((p) => p.$2).reduce(math.max);
    final summary = current.isEmpty
        ? 'No readings yet this cycle.'
        : t(cLo) == t(cHi)
        ? '${current.length} ${current.length == 1 ? 'reading' : 'readings'} this cycle: ${t(cLo)}.'
        : '${current.length} readings this cycle, ${t(cLo)} to ${t(cHi)}.';
    Widget key(Color c, String l, {bool faint = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 14, height: faint ? 2 : 3, color: c),
        const SizedBox(width: LdSpace.xs),
        Text(l, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    );
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(LdSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(summary, style: text.bodyMedium),
            const SizedBox(height: LdSpace.sm),
            ExcludeSemantics(
              child: Wrap(
                spacing: LdSpace.lg,
                children: [
                  key(LdColors.riverSlate, 'This cycle'),
                  if (previous.isNotEmpty)
                    key(scheme.onSurfaceVariant.withValues(alpha: 0.45), 'Previous cycle', faint: true),
                ],
              ),
            ),
            const SizedBox(height: LdSpace.sm),
            Semantics(
              label: 'Temperature chart. $summary',
              excludeSemantics: true,
              child: CustomPaint(
                size: const Size.fromHeight(150),
                painter: _TempPainter(
                  current: current,
                  previous: previous,
                  lo: lo,
                  hi: hi,
                  fahrenheit: fahrenheit,
                  line: LdColors.riverSlate,
                  faint: scheme.onSurfaceVariant.withValues(alpha: 0.45),
                  grid: scheme.onSurface.withValues(alpha: 0.08),
                  ink: scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: LdSpace.sm),
            Text(
              'Some people see a small rise that lasts after ovulation. One reading can be '
              'thrown off by sleep, illness or alcohol, so look at the overall shape.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _TempPainter extends CustomPainter {
  _TempPainter({
    required this.current,
    required this.previous,
    required this.lo,
    required this.hi,
    required this.fahrenheit,
    required this.line,
    required this.faint,
    required this.grid,
    required this.ink,
  });

  final List<(int, double)> current;
  final List<(int, double)> previous;
  final double lo;
  final double hi;
  final bool fahrenheit;
  final Color line;
  final Color faint;
  final Color grid;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 40.0, bottom = 16.0;
    final w = size.width - left - 4, h = size.height - bottom - 4;
    // At least 0.6 °C tall so tiny wobbles don't look dramatic.
    final mid = (lo + hi) / 2, span = math.max(0.6, hi - lo + 0.2);
    final yLo = mid - span / 2, yHi = mid + span / 2;
    final days = [...current, ...previous].map((p) => p.$1).fold(28, math.max);
    Offset at(int day, double c) =>
        Offset(left + (day - 1) / math.max(1, days - 1) * w, 4 + (yHi - c) / (yHi - yLo) * h);

    final tp = TextPainter(textDirection: TextDirection.ltr);
    void label(String s, Offset o, {bool right = false}) {
      tp.text = TextSpan(
        text: s,
        style: TextStyle(fontSize: 10, color: ink),
      );
      tp.layout();
      tp.paint(canvas, Offset(right ? o.dx - tp.width : o.dx - tp.width / 2, o.dy));
    }

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final c = yLo + (yHi - yLo) * i / 3;
      final y = 4 + (yHi - c) / (yHi - yLo) * h;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), gridPaint);
      label((fahrenheit ? cToF(c) : c).toStringAsFixed(fahrenheit ? 1 : 2), Offset(left - 6, y - 6), right: true);
    }
    for (final d in [1, 7, 14, 21, 28, 35, 42]) {
      if (d > days) break;
      label('$d', Offset(at(d, yLo).dx, size.height - bottom + 2));
    }

    void series(List<(int, double)> pts, Color c, double width, {bool dots = false}) {
      if (pts.isEmpty) return;
      final p = Paint()
        ..color = c
        ..strokeWidth = width
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round;
      final path = Path()..moveTo(at(pts.first.$1, pts.first.$2).dx, at(pts.first.$1, pts.first.$2).dy);
      for (final q in pts.skip(1)) {
        final o = at(q.$1, q.$2);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, p);
      if (dots) {
        for (final q in pts) {
          canvas.drawCircle(at(q.$1, q.$2), 3.2, Paint()..color = c);
        }
      }
    }

    series(previous, faint, 1.5);
    series(current, line, 2.2, dots: true);
  }

  @override
  bool shouldRepaint(_TempPainter o) =>
      // The lists are rebuilt each time; compare what is in them.
      !listEquals(o.current, current) ||
      !listEquals(o.previous, previous) ||
      o.lo != lo ||
      o.hi != hi ||
      o.fahrenheit != fahrenheit ||
      o.line != line ||
      o.faint != faint ||
      o.grid != grid ||
      o.ink != ink;
}
