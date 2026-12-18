import 'package:material_ui/material_ui.dart';

import '../../core/local_date.dart';
import '../theme.dart';
import 'day_mark.dart';
import 'motion.dart';
import 'tokens.dart';

/// A horizontal strip of the current cycle's days, today centred: recorded
/// period, predicted period, fertile window and ovulation use the same marks
/// as the calendar. Tapping a past day opens it for logging.
class CycleTimeline extends StatefulWidget {
  const CycleTimeline({
    super.key,
    required this.start,
    required this.length,
    required this.today,
    required this.kindOf,
    required this.hasLog,
    required this.onTapDay,
  });

  /// First day of the current cycle.
  final LocalDate start;

  /// Days to show from [start] (the cycle so far plus the predicted rest).
  final int length;
  final LocalDate today;
  final DayKind Function(LocalDate) kindOf;
  final bool Function(LocalDate) hasLog;
  final ValueChanged<LocalDate> onTapDay;

  static const itemWidth = 48.0;

  @override
  State<CycleTimeline> createState() => _CycleTimelineState();
}

class _CycleTimelineState extends State<CycleTimeline> {
  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  static const _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final todayIndex = widget.today.daysSince(widget.start);
    return LayoutBuilder(builder: (context, box) {
      // Start with today in the middle of the strip.
      _scroll ??= ScrollController(
        initialScrollOffset: (todayIndex * CycleTimeline.itemWidth - (box.maxWidth - CycleTimeline.itemWidth) / 2)
            .clamp(0.0, double.infinity),
      );
      return SizedBox(
        height: 100, // room for labels at the 1.3x text cap
        child: ListView.builder(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          itemCount: widget.length,
          itemExtent: CycleTimeline.itemWidth,
          itemBuilder: (context, i) {
            final d = widget.start.addDays(i);
            final isToday = d == widget.today;
            final future = d.isAfter(widget.today);
            final kind = widget.kindOf(d);
            final k = dayKindLabel(kind);
            return Semantics(
              button: !future,
              label: 'Cycle day ${i + 1}, ${formatLong(d)}${k.isEmpty ? '' : ', $k'}${isToday ? ', today' : ''}',
              excludeSemantics: true,
              child: PressScale(
                scale: 0.9,
                child: InkWell(
                  borderRadius: BorderRadius.circular(LdRadius.chip),
                  onTap: future
                      ? null
                      : () {
                          LdHaptics.select();
                          widget.onTapDay(d);
                        },
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        isToday ? 'Today' : _weekdays[d.weekday - 1],
                        // Cells are fixed-size: grow with text size, but only so far.
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                        style: LdType.label(isToday ? scheme.primary : scheme.onSurfaceVariant)
                            .copyWith(fontSize: 10, letterSpacing: 0.4),
                      ),
                      const SizedBox(height: 4),
                      DayMark(
                        kind: kind,
                        label: '${d.day}',
                        isToday: isToday,
                        hasLog: widget.hasLog(d),
                        dimmed: future,
                        size: 38,
                        textStyle: const TextStyle(fontSize: 14),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${i + 1}',
                        // Cells are fixed-size: grow with text size, but only so far.
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                        style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
    });
  }
}
