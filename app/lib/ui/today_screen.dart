import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';
import '../data/providers.dart';
import '../data/repositories.dart';
import '../domain/astro/lunar_alignment.dart';
import '../domain/astro/moon.dart';
import '../domain/categories.dart';
import '../domain/cycle_phase.dart';
import '../domain/period_ranges.dart';
import '../domain/predictions.dart';
import 'day_log_sheet.dart';
import 'design/phase_content.dart';
import 'design/tokens.dart';
import 'theme.dart';
import 'willow/willow_painter.dart';
import 'willow/willow_view.dart';

/// Where today sits in the cycle, worked out from logged periods and the
/// prediction. Null fields mean there is not enough data yet.
class TodayCycle {
  const TodayCycle({this.cycleDay, this.position, this.current, this.onPeriod = false, this.fertile = false});
  final int? cycleDay;
  final PhasePosition? position;
  final PeriodRange? current;
  final bool onPeriod;
  final bool fertile;

  static TodayCycle of(List<PeriodRange> periods, Prediction? prediction, LocalDate today) {
    final cycleDay = PeriodRanges.cycleDay(periods, today);
    final current = PeriodRanges.latestStartedBy(periods, today);
    if (cycleDay == null || current == null) return const TodayCycle();
    final onPeriod = current.contains(today);
    PhasePosition? position;
    var fertile = false;
    if (prediction != null) {
      final window = prediction.windows.where((w) => !w.ovulation.isBefore(current.start)).firstOrNull;
      final ovulationDay = window == null
          ? prediction.cycleLength - prediction.lutealLength
          : window.ovulation.daysSince(current.start) + 1;
      position = PhasePosition.of(
        cycleDay: cycleDay,
        // While bleeding, today is still menstrual even past the usual length.
        periodLength: onPeriod ? (current.lengthDays < cycleDay ? cycleDay : current.lengthDays) : current.lengthDays,
        ovulationDay: ovulationDay,
      );
      fertile = !onPeriod && (window?.contains(today) ?? false);
    }
    return TodayCycle(cycleDay: cycleDay, position: position, current: current, onPeriod: onPeriod, fertile: fertile);
  }
}

class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> {
  final _willow = WillowController();

  @override
  void dispose() {
    _willow.dispose();
    super.dispose();
  }

  void _confirm(String what) {
    if (!mounted) return;
    _willow.dropLeaf();
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(what), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final periods = ref.watch(periodsProvider).value ?? const [];
    final log = ref.watch(dayLogProvider(today)).value;
    final prediction = ref.watch(predictionProvider);
    final goal = ref.watch(settingsProvider).value?.goal ?? Goal.track;
    final cycle = TodayCycle.of(periods, prediction, today);
    final moon = MoonDay.forLocalDay(today.toDateTime());
    final phase = cycle.position?.phase;
    final feelingKey = log?.of(Category.feeling).firstOrNull;
    final atmosphere = Atmosphere.values.where((a) => a.name == feelingKey).firstOrNull ?? Atmosphere.still;
    // Winter (menstrual) and the empty state are night scenes.
    final darkScene = phase == null || phase == CyclePhase.menstrual;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final height = MediaQuery.sizeOf(context).height;

    final logged = [
      if (log != null)
        for (final c in Category.values)
          if (c != Category.note && c != Category.feeling)
            for (final v in log.of(c)) optionLabel(c, v),
    ];

    void showMoon() => _showMoonSheet(context, moon, cycle);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: darkScene ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(
              height: (height * 0.52).clamp(360.0, 560.0),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  WillowView(
                    season: cycle.position?.season ?? 0,
                    moonElongation: moon.elongation,
                    atmosphere: atmosphere,
                    controller: _willow,
                    onMoonTap: showMoon,
                    semanticLabel: phase == null
                        ? 'Willow at night. ${moon.phase.label}.'
                        : 'Willow in ${phase.season.toLowerCase()}, ${phase.label} phase. ${moon.phase.label}.',
                  ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(LdSpace.lg, LdSpace.md, LdSpace.lg, 0),
                      child: Text(
                        formatLong(today),
                        style: LdType.title(darkScene ? LdColors.inkDark : LdColors.inkLight).copyWith(fontSize: 18),
                      ),
                    ),
                  ),
                  Positioned(
                    left: LdSpace.lg,
                    right: LdSpace.lg,
                    bottom: LdSpace.lg,
                    child: _CycleGlass(cycle: cycle, today: today, moon: moon, dark: darkScene, onMoonTap: showMoon),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.all(LdSpace.lg),
            sliver: SliverList.list(
              children: [
                _QuickLog(
                  onPeriod: cycle.onPeriod,
                  onTogglePeriod: () async {
                    await ref.read(periodRepositoryProvider).toggleDay(today);
                    _confirm(cycle.onPeriod ? 'Removed today from your period' : 'Period logged');
                  },
                  onLog: () => showDayLogSheet(context, today),
                ),
                if (prediction != null) ...[
                  const SizedBox(height: LdSpace.lg),
                  _PredictionCard(prediction: prediction, today: today, onPeriod: cycle.onPeriod, goal: goal),
                ],
                const SizedBox(height: LdSpace.xl),
                Text('HOW DOES TODAY FEEL?', style: LdType.label(scheme.onSurfaceVariant)),
                const SizedBox(height: LdSpace.sm),
                Wrap(
                  spacing: LdSpace.sm,
                  runSpacing: LdSpace.xs,
                  children: [
                    for (final a in Atmosphere.values)
                      ChoiceChip(
                        label: Text(a.feeling),
                        tooltip: 'Shows ${a.label.toLowerCase()} in the willow scene',
                        selected: feelingKey == a.name,
                        onSelected: (on) async {
                          await ref
                              .read(entryRepositoryProvider)
                              .setValues(today, Category.feeling, on ? {a.name} : const {});
                          if (on) _confirm('Feeling ${a.feeling.toLowerCase()} logged');
                        },
                      ),
                  ],
                ),
                if (logged.isNotEmpty || (log?.note ?? '').isNotEmpty) ...[
                  const SizedBox(height: LdSpace.xl),
                  Text('LOGGED TODAY', style: LdType.label(scheme.onSurfaceVariant)),
                  const SizedBox(height: LdSpace.sm),
                  Wrap(spacing: LdSpace.sm, runSpacing: LdSpace.xs, children: [for (final l in logged) Chip(label: Text(l))]),
                  if ((log?.note ?? '').isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: LdSpace.sm), child: Text(log!.note!, style: text.bodyMedium)),
                ],
                if (phase != null) ...[
                  const SizedBox(height: LdSpace.xl),
                  Text('FOR THIS PHASE', style: LdType.label(scheme.onSurfaceVariant)),
                ],
              ],
            ),
          ),
          if (phase != null)
            SliverToBoxAdapter(
              child: SizedBox(
                height: MediaQuery.textScalerOf(context).scale(150) + 24,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: LdSpace.lg),
                  children: [for (final c in phaseCards[phase]!) _PhaseCardView(card: c)],
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: LdSpace.xl)),
        ],
      ),
    );
  }
}

void _showMoonSheet(BuildContext context, MoonDay moon, TodayCycle cycle) {
  final start = cycle.current?.start;
  final alignment = start == null ? null : LunarAlignment.forPeriodStart(start.toDateTime());
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      final ink = Theme.of(context).colorScheme.onSurface;
      final soft = Theme.of(context).colorScheme.onSurfaceVariant;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(LdSpace.xl, 0, LdSpace.xl, LdSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('TONIGHT', style: LdType.label(soft)),
              const SizedBox(height: LdSpace.xs),
              Text(moon.phase.label, style: LdType.display(ink)),
              const SizedBox(height: LdSpace.md),
              Wrap(
                spacing: LdSpace.sm,
                runSpacing: LdSpace.sm,
                children: [
                  Chip(label: Text('${(moon.illumination * 100).round()}% lit')),
                  Chip(label: Text('Moon in ${moon.sign.label}')),
                  if (cycle.cycleDay != null) Chip(label: Text('Cycle day ${cycle.cycleDay}')),
                  if (cycle.position != null) Chip(label: Text('${cycle.position!.phase.label} phase')),
                ],
              ),
              if (alignment != null) ...[
                const SizedBox(height: LdSpace.xl),
                Text(alignment.label, style: LdType.title(ink)),
                const SizedBox(height: LdSpace.xs),
                Text(alignment.meaning, style: LdType.body(ink)),
              ],
              const SizedBox(height: LdSpace.sm),
              Text(LunarAlignment.disclaimer, style: LdType.body(soft).copyWith(fontSize: 13)),
              const SizedBox(height: LdSpace.xl),
              Text('REFLECTION', style: LdType.label(soft)),
              const SizedBox(height: LdSpace.xs),
              Text(
                moon.phase.isWaxing
                    ? 'The moon is growing. What would you like to build on?'
                    : 'What feels complete, and what can rest?',
                style: LdType.title(ink).copyWith(fontStyle: FontStyle.italic),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _CycleGlass extends StatelessWidget {
  const _CycleGlass({required this.cycle, required this.today, required this.moon, required this.dark, required this.onMoonTap});
  final TodayCycle cycle;
  final LocalDate today;
  final MoonDay moon;
  final bool dark;
  final VoidCallback onMoonTap;

  @override
  Widget build(BuildContext context) {
    final ink = dark ? LdColors.inkDark : LdColors.inkLight;
    final soft = ink.withValues(alpha: 0.8);
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final c = cycle;

    final Widget summary;
    if (c.cycleDay == null) {
      summary = Text('Log your period to get started', style: LdType.title(ink));
    } else {
      final label = c.onPeriod ? 'PERIOD' : 'CYCLE DAY';
      final number = c.onPeriod ? 'Day ${today.daysSince(c.current!.start) + 1}' : '${c.cycleDay}';
      final detail = [
        if (c.position != null) '${c.position!.phase.label} phase',
        if (c.fertile) 'Fertile window',
        if (c.position != null) 'Estimated',
      ].join(' · ');
      summary = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: LdType.label(soft)),
          Text(number, style: LdType.number(ink)),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: LdSpace.xs),
            Text(detail, style: LdType.body(ink)),
          ],
        ],
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(LdRadius.card),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: const EdgeInsets.all(LdSpace.lg),
          decoration: BoxDecoration(
            color: (dark ? const Color(0xFF10162A) : LdColors.cream).withValues(alpha: dark ? 0.72 : 0.8),
            border: Border.all(color: Colors.white.withValues(alpha: dark ? 0.12 : 0.45)),
            borderRadius: BorderRadius.circular(LdRadius.card),
          ),
          child: Flex(
            // Side by side normally; stacked when text is enlarged.
            direction: big ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: big ? CrossAxisAlignment.start : CrossAxisAlignment.end,
            mainAxisSize: big ? MainAxisSize.min : MainAxisSize.max,
            children: [
              if (big) summary else Expanded(child: summary),
              Semantics(
                button: true,
                label: 'Moon details: ${moon.phase.label}',
                excludeSemantics: true,
                child: InkWell(
                  onTap: onMoonTap,
                  borderRadius: BorderRadius.circular(LdRadius.chip),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                    child: Padding(
                      padding: const EdgeInsets.all(LdSpace.sm),
                      child: Column(
                        crossAxisAlignment: big ? CrossAxisAlignment.start : CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.nightlight_round, color: ink, size: 20),
                          const SizedBox(height: LdSpace.xs),
                          Text(moon.phase.label, style: LdType.body(ink).copyWith(fontSize: 14)),
                          Text('Moon in ${moon.sign.label}', style: LdType.body(soft).copyWith(fontSize: 13)),
                        ],
                      ),
                    ),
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

class _QuickLog extends StatelessWidget {
  const _QuickLog({required this.onPeriod, required this.onTogglePeriod, required this.onLog});
  final bool onPeriod;
  final VoidCallback onTogglePeriod;
  final VoidCallback onLog;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget action(IconData icon, String label, Color tint, VoidCallback onTap) => Expanded(
          child: Material(
            color: Color.alphaBlend(tint.withValues(alpha: 0.14), scheme.surface),
            borderRadius: BorderRadius.circular(LdRadius.chip),
            child: InkWell(
              borderRadius: BorderRadius.circular(LdRadius.chip),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: LdSpace.md, horizontal: LdSpace.sm),
                child: Column(
                  children: [
                    Icon(icon, color: scheme.brightness == Brightness.dark ? scheme.onSurface : tint),
                    const SizedBox(height: LdSpace.xs),
                    Text(label, textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurface, fontSize: 14)),
                  ],
                ),
              ),
            ),
          ),
        );
    return Row(
      children: [
        action(onPeriod ? Icons.close : Icons.water_drop_outlined, onPeriod ? 'Not a period day' : 'Period today',
            LdColors.period, onTogglePeriod),
        const SizedBox(width: LdSpace.sm),
        action(Icons.edit_note, 'Log today', LdColors.deepBotanical, onLog),
      ],
    );
  }
}

class _PhaseCardView extends StatelessWidget {
  const _PhaseCardView({required this.card});
  final PhaseCard card;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = switch (card.kind) {
      'Spiritual' => LdColors.lavender,
      'Nourish' => LdColors.moss,
      _ => LdColors.amber,
    };
    return Container(
      width: 220,
      margin: const EdgeInsets.only(right: LdSpace.md),
      padding: const EdgeInsets.all(LdSpace.lg),
      decoration: BoxDecoration(
        color: Color.alphaBlend(tint.withValues(alpha: 0.10), scheme.surface),
        borderRadius: BorderRadius.circular(LdRadius.card),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(card.kind.toUpperCase(), style: LdType.label(scheme.onSurfaceVariant)),
          const SizedBox(height: LdSpace.sm),
          Text(card.title, style: LdType.title(scheme.onSurface).copyWith(fontSize: 18)),
          const SizedBox(height: LdSpace.xs),
          Expanded(
            child: Text(
              card.body,
              style: LdType.body(scheme.onSurfaceVariant).copyWith(fontSize: 13.5),
              overflow: TextOverflow.fade,
            ),
          ),
        ],
      ),
    );
  }
}

class _PredictionCard extends StatelessWidget {
  const _PredictionCard({required this.prediction, required this.today, required this.onPeriod, required this.goal});

  final Prediction prediction;
  final LocalDate today;
  final bool onPeriod;
  final Goal goal;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = prediction;
    final next = p.next;
    final untilNext = next.start.daysSince(today);
    final window = p.windows.firstWhere((w) => !w.end.isBefore(today), orElse: () => p.windows.last);

    final rows = <(IconData, Color, String, String?)>[
      if (!onPeriod)
        (
          Icons.water_drop_outlined,
          periodColor,
          p.lateDays > 0
              ? 'Period is ${days(p.lateDays)} late'
              : untilNext == 0
                  ? 'Period may start today'
                  : 'Next period in ${days(untilNext)}',
          p.lateDays > 0 ? null : '${formatLong(next.start)} · ± ${days(p.spread)}',
        )
      else
        (Icons.water_drop_outlined, periodColor, 'Next period around ${formatShort(next.start)}', '± ${days(p.spread)}'),
      (
        Icons.spa_outlined,
        fertileColor,
        window.ovulation == today
            ? 'Ovulation day (estimate)'
            : window.contains(today)
                ? 'Fertile window'
                : 'Fertile window in ${days(window.start.daysSince(today))}',
        window.confirmed
            ? 'Ovulation ${formatShort(window.ovulation)}, from your LH test'
            : 'Ovulation expected ${formatShort(window.ovulation)}',
      ),
    ];

    final notes = [
      if (p.basedOnCycles == 0)
        'Based on your usual cycle length. Predictions improve as you log periods.'
      else
        'Based on your last ${p.basedOnCycles} cycles (average ${days(p.cycleLength)}).',
      if (p.irregular) 'Your cycles vary quite a lot, so these dates are less certain.',
      if (goal == Goal.avoid) 'Predictions are estimates and are not a method of contraception.',
    ];

    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(LdSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (icon, color, title, subtitle) in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(icon, color: color),
                title: Text(title),
                subtitle: subtitle == null ? null : Text(subtitle),
              ),
            for (final n in notes)
              Padding(padding: const EdgeInsets.only(top: LdSpace.xs), child: Text(n, style: text.bodySmall)),
          ],
        ),
      ),
    );
  }
}
