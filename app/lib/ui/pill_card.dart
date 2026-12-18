import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';
import '../domain/pill.dart';
import 'design/motion.dart';
import 'design/tokens.dart';
import 'theme.dart';

/// Today's pill: where today is in the pack, a one-tap "taken", and the
/// pack drawn like a blister strip, a row per week.
class PillCard extends StatelessWidget {
  const PillCard({super.key, required this.pack, required this.today, required this.taken, required this.onToggle});

  final PillPack pack;
  final LocalDate today;

  /// Epoch days with a pill logged as taken.
  final Set<int> taken;

  /// Logs or un-logs the pill for a day; [wasTaken] is its state before.
  final void Function(LocalDate day, bool wasTaken) onToggle;

  /// The most weeks drawn at once, so long packs stay compact.
  static const maxRows = 5;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final d = pack.dayOf(today);
    final takenToday = taken.contains(today.epochDay);
    final notLogged = pack.notLogged(today, taken);

    final String title;
    final String subtitle;
    if (d == null) {
      title = 'Your pack starts ${formatShort(pack.start)}';
      subtitle = 'Change it in Settings, Pill.';
    } else if (d.active) {
      title = 'Pill ${d.number} of ${pack.active}';
      subtitle = takenToday ? 'Taken today' : 'Not logged yet today';
    } else {
      title = 'Pill-free day ${d.number - pack.active} of ${pack.free}';
      subtitle = 'Next pack starts ${formatShort(pack.nextPackStart(today)!)}';
    }

    // The strip runs nearly edge to edge so each pill stays a comfortable
    // tap target on small phones; text keeps the usual inset.
    const inset = EdgeInsets.symmetric(horizontal: LdSpace.sm);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: LdSpace.sm, vertical: LdSpace.lg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(LdRadius.card),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: inset,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final heading = Row(
                  children: [
                    Icon(Icons.medication_outlined, color: scheme.primary),
                    const SizedBox(width: LdSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: LdType.title(scheme.onSurface).copyWith(fontSize: 18)),
                          Text(subtitle, style: LdType.body(scheme.onSurfaceVariant).copyWith(fontSize: 14)),
                        ],
                      ),
                    ),
                  ],
                );
                if (d == null || !d.active) return heading;
                final button = PressScale(
                  child: takenToday
                      ? OutlinedButton.icon(
                          onPressed: () => onToggle(today, true),
                          icon: const Icon(Icons.check),
                          label: const Text('Taken'),
                        )
                      : FilledButton(onPressed: () => onToggle(today, false), child: const Text('Mark taken')),
                );
                // Side by side when there's room; the button drops below with
                // large text or on narrow screens.
                final roomy = constraints.maxWidth >= 300 && MediaQuery.textScalerOf(context).scale(10) <= 13;
                return roomy
                    ? Row(
                        children: [
                          Expanded(child: heading),
                          const SizedBox(width: LdSpace.sm),
                          button,
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          heading,
                          const SizedBox(height: LdSpace.sm),
                          button,
                        ],
                      );
              },
            ),
          ),
          if (d != null) ...[
            const SizedBox(height: LdSpace.md),
            _PackStrip(pack: pack, day: d, today: today, taken: taken, onToggle: onToggle),
            const SizedBox(height: LdSpace.sm),
            Padding(
              padding: inset,
              child: Text(
                notLogged.isEmpty
                    ? 'Tap a pill to log or unlog it.'
                    : '${notLogged.length == 1 ? '1 earlier pill is' : '${notLogged.length} earlier pills are'} '
                          'not logged. Tap a pill to log it. If you\'ve missed a pill, '
                          'check your pill\'s leaflet or ask a pharmacist.',
                style: LdType.body(scheme.onSurfaceVariant).copyWith(fontSize: 13),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PackStrip extends StatelessWidget {
  const _PackStrip({
    required this.pack,
    required this.day,
    required this.today,
    required this.taken,
    required this.onToggle,
  });

  final PillPack pack;
  final PillDay day;
  final LocalDate today;
  final Set<int> taken;
  final void Function(LocalDate day, bool wasTaken) onToggle;

  @override
  Widget build(BuildContext context) {
    final rows = (pack.length / 7).ceil();
    final todayRow = (day.number - 1) ~/ 7;
    // Long packs: show the weeks leading up to today, and the next one.
    final first = rows <= PillCard.maxRows
        ? 0
        : math.max(0, math.min(todayRow - PillCard.maxRows + 2, rows - PillCard.maxRows));
    final last = math.min(rows, first + PillCard.maxRows);
    return Column(
      children: [
        for (var r = first; r < last; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(
                  child: r * 7 + c < pack.length
                      ? _Pill(
                          index: r * 7 + c,
                          pack: pack,
                          date: day.packStart.addDays(r * 7 + c),
                          today: today,
                          taken: taken,
                          onToggle: onToggle,
                        )
                      : const SizedBox(height: 44),
                ),
            ],
          ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.index,
    required this.pack,
    required this.date,
    required this.today,
    required this.taken,
    required this.onToggle,
  });

  final int index;
  final PillPack pack;
  final LocalDate date;
  final LocalDate today;
  final Set<int> taken;
  final void Function(LocalDate day, bool wasTaken) onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = index < pack.active;
    final isTaken = taken.contains(date.epochDay);
    final isToday = date == today;
    final future = date.isAfter(today);
    final tappable = active && !future;
    final number = '${index + 1}';
    final textScaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);

    final Widget mark;
    final String state;
    if (!active) {
      // Pill-free: a short bar, not a circle, so it differs by shape.
      state = 'pill-free day';
      mark = Container(
        width: 14,
        height: 4,
        decoration: BoxDecoration(
          color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(2),
        ),
      );
    } else if (isTaken) {
      state = 'taken';
      mark = Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
        child: Icon(Icons.check, size: 18, color: scheme.onPrimary),
      );
    } else {
      state = future ? 'to come' : 'not logged';
      mark = Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: future ? scheme.outlineVariant : scheme.primary, width: isToday ? 2.5 : 1.5),
        ),
        child: Text(
          number,
          textScaler: textScaler,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
            color: future ? scheme.onSurfaceVariant : scheme.onSurface,
          ),
        ),
      );
    }

    final label =
        '${active ? 'Pill $number' : 'Day $number'}, ${formatShort(date)}'
        '${isToday ? ', today' : ''}, $state';
    final cell = SizedBox(height: 44, child: Center(child: mark));
    return Semantics(
      label: label,
      button: tappable,
      excludeSemantics: true,
      child: tappable
          ? InkResponse(
              radius: 22,
              onTap: () {
                LdHaptics.select();
                onToggle(date, isTaken);
              },
              child: cell,
            )
          : cell,
    );
  }
}
