import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/providers.dart';
import '../domain/categories.dart';
import '../domain/insights.dart';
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
    final periods = ref.watch(periodsProvider).value ?? const [];
    final today = ref.watch(todayProvider);
    if (periods.isEmpty) return const _Empty();

    final history = cycleHistory(periods, today);
    final lengths = [for (final c in history) ?c.lengthDays];
    final avgCycle = lengths.isEmpty ? null : (lengths.reduce((a, b) => a + b) / lengths.length).round();
    final avgPeriod = (history.map((c) => c.periodDays).reduce((a, b) => a + b) / history.length).round();
    final reg = regularity(lengths);
    final expected = ref.watch(predictionProvider)?.cycleLength ?? avgCycle ?? 28;
    final logs = ref.watch(recentLogsProvider).value ?? const {};
    final patterns = logPatterns(periods, logs);
    final shown = [for (final p in patterns) if (_filter == null || p.category == _filter) p];

    final newestFirst = history.reversed.toList();
    final rows = _showAll ? newestFirst : newestFirst.take(6).toList();
    final scaleMax = math.max(
      40,
      [for (final c in history) c.lengthDays ?? math.max(c.daysSoFar, expected)].reduce(math.max),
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
                  hint: avgCycle == null ? 'Shows after your second period' : 'From ${lengths.length} ${lengths.length == 1 ? 'cycle' : 'cycles'}',
                ),
              ),
              const SizedBox(width: LdSpace.md),
              Expanded(
                child: _Stat(
                  label: 'Average period',
                  value: days(avgPeriod),
                  hint: 'From ${history.length} ${history.length == 1 ? 'period' : 'periods'}',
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
                            if (diff != null)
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
    canvas.drawRRect(
      RRect.fromLTRBR(x0, top, x0 + length * unit * progress, top + h, r),
      Paint()..color = fill,
    );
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
      final paint = Paint()
        ..color = c == 0 ? empty : Color.lerp(color.withValues(alpha: 0.25), color, c / maxC)!;
      canvas.drawRRect(
        RRect.fromLTRBR(i * cell + 0.75, 0, (i + 1) * cell - 0.75, barH, const Radius.circular(2)),
        paint,
      );
    }
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (final d in [1, 7, 14, 21, 28, 35]) {
      if (d > counts.length) break;
      tp.text = TextSpan(text: '$d', style: TextStyle(fontSize: 9, color: ink));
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
