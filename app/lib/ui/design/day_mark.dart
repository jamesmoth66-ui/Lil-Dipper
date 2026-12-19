import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/local_date.dart';
import '../../domain/period_ranges.dart';
import '../../domain/predictions.dart';
import 'tokens.dart';

/// What a day shows, recorded data winning over predictions.
enum DayKind { none, period, predictedPeriod, fertile, ovulation }

DayKind dayKindOf(LocalDate d, List<PeriodRange> periods, Prediction? prediction, {required LocalDate today}) {
  if (PeriodRanges.isPeriodDay(periods, d)) return DayKind.period;
  if (prediction != null && restOfCurrentPeriod(d, periods, prediction.periodLength, today)) {
    return DayKind.predictedPeriod;
  }
  return switch (prediction?.on(d) ?? DayPrediction.none) {
    DayPrediction.period => DayKind.predictedPeriod,
    DayPrediction.fertile => DayKind.fertile,
    DayPrediction.ovulation => DayKind.ovulation,
    DayPrediction.none => DayKind.none,
  };
}

/// True for the days still expected in a period that is going on now: the
/// latest period was logged today or yesterday and is shorter so far than
/// the usual [periodLength]. Only today and later days count.
bool restOfCurrentPeriod(LocalDate d, List<PeriodRange> periods, int periodLength, LocalDate today) {
  if (d.isBefore(today) || periods.isEmpty) return false;
  final last = periods.reduce((a, b) => b.start.isAfter(a.start) ? b : a);
  if (last.end.isBefore(today.addDays(-1)) || last.start.isAfter(today)) return false;
  return d.isAfter(last.end) && d.isBefore(last.start.addDays(periodLength));
}

/// Words for screen readers (and tooltips).
String dayKindLabel(DayKind k) => switch (k) {
  DayKind.period => 'period day',
  DayKind.predictedPeriod => 'period predicted',
  DayKind.fertile => 'fertile window, estimated',
  DayKind.ovulation => 'estimated ovulation',
  DayKind.none => '',
};

/// The calendar-day mark from the design system: solid terracotta for a
/// recorded period, a dashed ring for a predicted one, a soft band for the
/// fertile window, a diamond for ovulation, a bold ring for today and a dot
/// when something is logged. Shapes differ, so colour is never the only cue.
class DayMark extends StatelessWidget {
  const DayMark({
    super.key,
    required this.kind,
    required this.label,
    this.isToday = false,
    this.hasLog = false,
    this.dimmed = false,
    this.selected = false,
    this.size = 40,
    this.textStyle,
  });

  final DayKind kind;
  final String label;
  final bool isToday;
  final bool hasLog;
  final bool dimmed;
  final bool selected;
  final double size;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final onSolid = kind == DayKind.period;
    final fg = onSolid
        ? Colors.white
        : dimmed && kind == DayKind.none
        ? scheme.onSurface.withValues(alpha: 0.38)
        : scheme.onSurface;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _DayMarkPainter(
          kind: kind,
          isToday: isToday,
          selected: selected,
          hasLog: hasLog,
          dark: dark,
          ring: scheme.primary,
          dot: onSolid ? Colors.white : scheme.primary,
        ),
        child: Center(
          child: Text(
            label,
            // Cells are fixed-size: grow with text size, but only so far.
            textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
            style: (textStyle ?? const TextStyle(fontSize: 15)).copyWith(
              color: fg,
              fontWeight: isToday || selected ? FontWeight.w600 : null,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class _DayMarkPainter extends CustomPainter {
  _DayMarkPainter({
    required this.kind,
    required this.isToday,
    required this.selected,
    required this.hasLog,
    required this.dark,
    required this.ring,
    required this.dot,
  });

  final DayKind kind;
  final bool isToday, selected, hasLog, dark;
  final Color ring, dot;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 3;
    final fill = Paint()..style = PaintingStyle.fill;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..isAntiAlias = true;

    if (selected) {
      canvas.drawCircle(c, r + 2.5, fill..color = ring.withValues(alpha: dark ? 0.28 : 0.14));
    }

    switch (kind) {
      case DayKind.period:
        canvas.drawCircle(c, r, fill..color = LdColors.period);
      case DayKind.predictedPeriod:
        canvas.drawCircle(c, r, fill..color = LdColors.period.withValues(alpha: dark ? 0.22 : 0.12));
        _dashedCircle(canvas, c, r, stroke..color = LdColors.period.withValues(alpha: dark ? 0.9 : 0.75));
      case DayKind.fertile:
        canvas.drawCircle(c, r, fill..color = dark ? LdColors.fertile.withValues(alpha: 0.32) : LdColors.fertileSoft);
      case DayKind.ovulation:
        final d = r * 1.08;
        final diamond = Path()
          ..moveTo(c.dx, c.dy - d)
          ..lineTo(c.dx + d, c.dy)
          ..lineTo(c.dx, c.dy + d)
          ..lineTo(c.dx - d, c.dy)
          ..close();
        canvas.drawPath(
          diamond,
          fill..color = dark ? LdColors.ovulation.withValues(alpha: 0.55) : LdColors.fertileSoft,
        );
        canvas.drawPath(diamond, stroke..color = dark ? LdColors.fertileSoft : LdColors.ovulation);
      case DayKind.none:
        break;
    }

    if (isToday) {
      canvas.drawCircle(
        c,
        r + 1.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = ring,
      );
    }
    if (hasLog) {
      canvas.drawCircle(Offset(c.dx, c.dy + r * 0.62), 2.4, Paint()..color = dot);
    }
  }

  void _dashedCircle(Canvas canvas, Offset c, double r, Paint p) {
    const dashes = 14;
    const sweep = 2 * math.pi / dashes;
    final rect = Rect.fromCircle(center: c, radius: r);
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect, i * sweep, sweep * 0.55, false, p);
    }
  }

  @override
  bool shouldRepaint(_DayMarkPainter o) =>
      o.kind != kind ||
      o.isToday != isToday ||
      o.selected != selected ||
      o.hasLog != hasLog ||
      o.dark != dark ||
      o.ring != ring ||
      o.dot != dot;
}
