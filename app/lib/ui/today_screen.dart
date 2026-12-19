import 'dart:math' as math;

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
import '../domain/today_insights.dart';
import 'day_log_sheet.dart';
import 'design/cycle_timeline.dart';
import 'design/day_mark.dart';
import 'design/option_icons.dart';
import 'design/motion.dart';
import 'design/phase_content.dart';
import 'design/tokens.dart';
import 'pill_card.dart';
import 'theme.dart';
import 'willow/willow_painter.dart';
import 'willow/willow_view.dart';

/// Where today sits in the cycle, worked out from logged periods and the
/// prediction. Null fields mean there is not enough data yet.
class TodayCycle {
  const TodayCycle({
    this.cycleDay,
    this.position,
    this.current,
    this.onPeriod = false,
    this.fertile = false,
    this.showPhase = true,
  });
  final int? cycleDay;
  final PhasePosition? position;
  final PeriodRange? current;
  final bool onPeriod;
  final bool fertile;

  /// False on the pill: the willow still follows the cycle's seasons, but
  /// phase names such as "Ovulation" would not describe what the body does.
  final bool showPhase;

  /// "Ovulation", "Luteal"…, or null when unknown or hidden.
  String? get phaseLabel => showPhase ? position?.phase.label : null;

  static TodayCycle of(List<PeriodRange> periods, Prediction? prediction, LocalDate today, {bool pill = false}) {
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
    return TodayCycle(
      cycleDay: cycleDay,
      position: position,
      current: current,
      onPeriod: onPeriod,
      fertile: !pill && fertile,
      showPhase: !pill,
    );
  }
}

class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> {
  final _willow = WillowController();

  /// True once the scene has scrolled up under the status bar, which then
  /// gets a solid backing so the clock never sits on top of cards.
  final _scrolledPast = ValueNotifier(false);

  @override
  void dispose() {
    _willow.dispose();
    _scrolledPast.dispose();
    super.dispose();
  }

  /// Confirms a log with a falling leaf, a haptic and a snackbar; [undo]
  /// adds an Undo action that reverses it.
  void _confirm(String what, {Future<void> Function()? undo}) {
    if (!mounted) return;
    _willow.dropLeaf();
    LdHaptics.confirm();
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(what),
          duration: Duration(seconds: undo == null ? 2 : 4),
          action: undo == null
              ? null
              : SnackBarAction(
                  label: 'Undo',
                  onPressed: () {
                    LdHaptics.select();
                    undo();
                  },
                ),
        ),
      );
  }

  Future<void> _togglePeriod(LocalDate day, bool wasOn) async {
    final repo = ref.read(periodRepositoryProvider);
    await repo.toggleDay(day);
    _confirm(wasOn ? 'Removed today from your period' : 'Period logged', undo: () => repo.toggleDay(day));
  }

  Future<void> _togglePill(LocalDate day, bool wasTaken) async {
    final entries = ref.read(entryRepositoryProvider);
    LdHaptics.confirm();
    await entries.setValues(day, Category.pill, wasTaken ? const {} : const {'taken'});
    final when = day == ref.read(todayProvider) ? 'today' : 'for ${formatShort(day)}';
    _confirm(
      wasTaken ? 'Pill unlogged $when' : 'Pill logged $when',
      undo: () => entries.setValues(day, Category.pill, wasTaken ? const {'taken'} : const {}),
    );
  }

  Future<void> _startedEarlier(LocalDate today) async {
    // Any day after the last recorded period, up to 90 days back.
    final lastEnd = PeriodRanges.sorted(ref.read(periodsProvider).value ?? const []).lastOrNull?.end;
    var first = today.addDays(-90);
    if (lastEnd != null && lastEnd.addDays(1).isAfter(first)) first = lastEnd.addDays(1);
    if (first.isAfter(today)) first = today;
    final repo = ref.read(periodRepositoryProvider);
    final yesterday = today.addDays(-1);
    final picked = await showDatePicker(
      context: context,
      helpText: 'When did it start?',
      initialDate: (yesterday.isBefore(first) ? first : yesterday).toDateTime(),
      firstDate: first.toDateTime(),
      lastDate: today.toDateTime(),
    );
    if (picked == null || !mounted) return;
    final start = LocalDate.fromDateTime(picked);
    await repo.addRange(start, today);
    _confirm('Period logged from ${formatShort(start)}');
  }

  /// Adds an insight's option to [day], keeping what was already logged.
  Future<void> _logFromInsight(LocalDate day, TodayInsight i) async {
    final (category, key) = (i.category!, i.key!);
    final entries = ref.read(entryRepositoryProvider);
    final before = {...?ref.read(dayLogProvider(day)).value?.of(category)};
    await entries.setValues(day, category, {...before, key});
    _confirm('${i.label} logged', undo: () => entries.setValues(day, category, before));
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final periodsState = ref.watch(periodsProvider);
    final periods = periodsState.value ?? const [];
    final log = ref.watch(dayLogProvider(today)).value;
    final prediction = ref.watch(predictionProvider);
    final settings = ref.watch(settingsProvider).value;
    // Until periods and settings have loaded, Today shows the scene only, so
    // it never flashes "Log your period to get started" or a wrong card.
    final loaded = periodsState.hasValue && settings != null;
    // Null while loading, so the card never flashes "not logged".
    final pillTaken = ref.watch(pillTakenDaysProvider).value;
    final insights = ref.watch(todayInsightsProvider);
    final goal = settings?.goal ?? Goal.track;
    final cycle = TodayCycle.of(periods, prediction, today, pill: settings?.pillPack != null);
    final moon = MoonDay.forLocalDay(today.toDateTime());
    final phase = cycle.position?.phase;
    final feelingKey = log?.of(Category.feeling).firstOrNull;
    final atmosphere = Atmosphere.values.where((a) => a.name == feelingKey).firstOrNull ?? Atmosphere.still;
    // Winter (menstrual) and the empty state are night scenes.
    final darkScene = phase == null || phase == CyclePhase.menstrual;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final height = MediaQuery.sizeOf(context).height;
    final lateBanner =
        loaded && prediction != null && prediction.lateDays > 0 && !cycle.onPeriod && settings.lateDismissedOn != today;

    final logged = [
      if (log != null)
        for (final c in Category.values)
          // The pill card already says whether today's pill is logged.
          if (c != Category.note && c != Category.feeling && !(c == Category.pill && settings?.pillPack != null))
            // Not until settings load, or °C shows for a moment before °F.
            if (c != Category.temperature || settings != null)
              for (final v in log.of(c))
                if (optionLabel(c, v, fahrenheit: settings?.fahrenheit ?? false, tags: settings?.tagLabels ?? const {})
                    case final l when l.isNotEmpty)
                  l,
    ];

    void showMoon() => _showMoonSheet(context, moon, cycle);

    final heroHeight = (height * 0.52).clamp(360.0, 560.0);
    final topInset = MediaQuery.paddingOf(context).top;

    return ValueListenableBuilder<bool>(
      valueListenable: _scrolledPast,
      builder: (context, past, scroller) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: darkScene && !past ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Stack(
          children: [
            scroller!,
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: topInset,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: past ? 1 : 0,
                  duration: LdMotion.of(context, LdMotion.medium),
                  child: ColoredBox(color: scheme.surface),
                ),
              ),
            ),
          ],
        ),
      ),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          if (n.depth == 0) _scrolledPast.value = n.metrics.pixels > heroHeight - topInset;
          return false;
        },
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height: heroHeight,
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
                          : cycle.phaseLabel == null
                          ? 'Willow in ${phase.season.toLowerCase()}. ${moon.phase.label}.'
                          : 'Willow in ${phase.season.toLowerCase()}, ${cycle.phaseLabel} phase. ${moon.phase.label}.',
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
                    if (loaded)
                      Positioned(
                        left: LdSpace.lg,
                        right: LdSpace.lg,
                        bottom: LdSpace.lg,
                        child: _CycleGlass(
                          cycle: cycle,
                          today: today,
                          moon: moon,
                          dark: darkScene,
                          onMoonTap: showMoon,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (loaded)
              SliverPadding(
                padding: const EdgeInsets.all(LdSpace.lg),
                sliver: SliverList.list(
                  children: [
                    _QuickLog(
                      onPeriod: cycle.onPeriod,
                      onTogglePeriod: () => _togglePeriod(today, cycle.onPeriod),
                      onLog: () {
                        LdHaptics.select();
                        showDayLogSheet(context, today);
                      },
                    ),
                    if (lateBanner) ...[
                      const SizedBox(height: LdSpace.lg),
                      FadeIn(
                        child: _LateBanner(
                          lateDays: prediction.lateDays,
                          onStartedToday: () => _togglePeriod(today, false),
                          onStartedEarlier: () => _startedEarlier(today),
                          onNotYet: () =>
                              ref.read(settingsRepositoryProvider).setAll({'late_dismissed_on': '${today.epochDay}'}),
                        ),
                      ),
                    ],
                    if ((settings.pillPack, pillTaken) case (final pack?, final taken?)) ...[
                      const SizedBox(height: LdSpace.lg),
                      PillCard(pack: pack, today: today, taken: taken, onToggle: _togglePill),
                    ],
                    // A long gap since the last period isn't a cycle worth drawing.
                    if (cycle.current != null && today.daysSince(cycle.current!.start) < 75) ...[
                      const SizedBox(height: LdSpace.xl),
                      Text('THIS CYCLE', style: LdType.label(scheme.onSurfaceVariant)),
                      const SizedBox(height: LdSpace.sm),
                      // Keyed by the cycle start so a new cycle scrolls back to today.
                      _Timeline(
                        key: ValueKey(cycle.current!.start),
                        cycle: cycle,
                        today: today,
                        onTapDay: (d) => showDayLogSheet(context, d),
                      ),
                    ],
                    if (prediction != null) ...[
                      const SizedBox(height: LdSpace.lg),
                      _PredictionCard(
                        prediction: prediction,
                        today: today,
                        onPeriod: cycle.onPeriod,
                        goal: goal,
                        // The late banner above already says it.
                        lateShown: lateBanner,
                      ),
                    ],
                    if (insights != null && insights.isNotEmpty) ...[
                      const SizedBox(height: LdSpace.xl),
                      Text('FROM YOUR LOGS', style: LdType.label(scheme.onSurfaceVariant)),
                      const SizedBox(height: LdSpace.sm),
                      for (final i in insights)
                        Padding(
                          key: ValueKey(i.id),
                          padding: const EdgeInsets.only(bottom: LdSpace.sm),
                          child: FadeIn(
                            child: _InsightCard(
                              insight: i,
                              onLog: i.kind == TodayInsightKind.pattern ? () => _logFromInsight(today, i) : null,
                              onHide: () async {
                                final undo = await _toggleCardPref('cards_hidden', i.id, settings);
                                if (undo != null) {
                                  _confirm(
                                    i.label == null
                                        ? 'Hidden. You won\'t see this note again'
                                        : 'Hidden. No more notes about ${i.label}',
                                    undo: undo,
                                  );
                                }
                              },
                            ),
                          ),
                        ),
                      Text('Based on what you logged. A guide, not a diagnosis.', style: text.bodySmall),
                    ],
                    const SizedBox(height: LdSpace.xl),
                    Text('HOW DOES TODAY FEEL?', style: LdType.label(scheme.onSurfaceVariant)),
                    const SizedBox(height: LdSpace.sm),
                    Wrap(
                      spacing: LdSpace.sm,
                      runSpacing: LdSpace.xs,
                      children: [
                        for (final a in Atmosphere.values)
                          PressScale(
                            child: Semantics(
                              hint: 'Shows ${a.label.toLowerCase()} in the willow scene',
                              child: ChoiceChip(
                                label: Text(a.feeling),
                                selected: feelingKey == a.name,
                                onSelected: (on) async {
                                  LdHaptics.select();
                                  final previous = feelingKey;
                                  final entries = ref.read(entryRepositoryProvider);
                                  await entries.setValues(today, Category.feeling, on ? {a.name} : const {});
                                  if (on) {
                                    _confirm(
                                      'Feeling ${a.feeling.toLowerCase()} logged',
                                      undo: () => entries.setValues(
                                        today,
                                        Category.feeling,
                                        previous == null ? const {} : {previous},
                                      ),
                                    );
                                  }
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (logged.isNotEmpty || (log?.note ?? '').isNotEmpty) ...[
                      const SizedBox(height: LdSpace.xl),
                      Text('LOGGED TODAY', style: LdType.label(scheme.onSurfaceVariant)),
                      const SizedBox(height: LdSpace.sm),
                      Wrap(
                        spacing: LdSpace.sm,
                        runSpacing: LdSpace.xs,
                        children: [for (final l in logged) Chip(label: Text(l))],
                      ),
                      if ((log?.note ?? '').isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: LdSpace.sm),
                          child: Text(log!.note!, style: text.bodyMedium),
                        ),
                    ],
                    if (phase != null) ...[
                      const SizedBox(height: LdSpace.xl),
                      Text(
                        cycle.showPhase ? 'FOR THIS PHASE' : 'FOR TODAY',
                        style: LdType.label(scheme.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
            if (loaded && phase != null)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: MediaQuery.textScalerOf(context).scale(150) + 64,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: LdSpace.lg),
                    children: [
                      for (final c in _orderedCards(phase, settings))
                        _PhaseCardView(
                          card: c,
                          liked: settings.likedCards.contains(c.id),
                          onLike: () => _toggleCardPref('cards_liked', c.id, settings),
                          onHide: () async {
                            final undo = await _toggleCardPref('cards_hidden', c.id, settings);
                            if (undo != null) _confirm('Hidden. You won\'t see "${c.title}" again', undo: undo);
                          },
                        ),
                    ],
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: LdSpace.xl)),
          ],
        ),
      ),
    );
  }
}

extension on _TodayScreenState {
  /// Liked cards first, hidden ones dropped.
  List<PhaseCard> _orderedCards(CyclePhase phase, AppSettings? s) {
    final hidden = s?.hiddenCards ?? const {};
    final liked = s?.likedCards ?? const {};
    final cards = phaseCards[phase]!.where((c) => !hidden.contains(c.id));
    // Stable: liked first, each group in its written order.
    return [...cards.where((c) => liked.contains(c.id)), ...cards.where((c) => !liked.contains(c.id))];
  }

  /// Flips [id] in the `cards_hidden` / `cards_liked` list and returns an
  /// undo that writes the list back as it was. Does nothing (returns null)
  /// until settings have loaded, so an early tap can't wipe the stored list.
  Future<Future<void> Function()?> _toggleCardPref(String key, String id, AppSettings? s) async {
    if (s == null) return null;
    final before = key == 'cards_hidden' ? s.hiddenCards : s.likedCards;
    final next = {...before};
    if (!next.remove(id)) next.add(id);
    LdHaptics.select();
    // Captured now: the undo may run after this screen is gone.
    final repo = ref.read(settingsRepositoryProvider);
    await repo.setAll({key: next.join('|')});
    return () => repo.setAll({key: before.join('|')});
  }
}

/// The cycle so far plus its predicted rest, as a day strip.
class _Timeline extends ConsumerWidget {
  const _Timeline({super.key, required this.cycle, required this.today, required this.onTapDay});
  final TodayCycle cycle;
  final LocalDate today;
  final ValueChanged<LocalDate> onTapDay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final periods = ref.watch(periodsProvider).value ?? const [];
    final prediction = ref.watch(predictionProvider);
    final start = cycle.current!.start;
    final soFar = today.daysSince(start) + 1;
    var length = soFar + 3;
    if (prediction != null) {
      final next = prediction.periods.where((p) => p.start.isAfter(start)).firstOrNull;
      if (next != null) length = math.max(length, next.start.daysSince(start) + next.lengthDays);
    }
    length = math.max(soFar, math.min(length, 75));
    final end = start.addDays(length - 1);
    final logged = <int>{};
    for (var m = start.firstOfMonth; !m.isAfter(end); m = m.addMonths(1)) {
      logged.addAll(ref.watch(monthEntryDaysProvider(m)).value ?? const {});
    }
    return CycleTimeline(
      start: start,
      length: length,
      today: today,
      kindOf: (d) => dayKindOf(d, periods, prediction, today: today),
      hasLog: (d) => logged.contains(d.epochDay),
      onTapDay: onTapDay,
    );
  }
}

class _LateBanner extends StatelessWidget {
  const _LateBanner({
    required this.lateDays,
    required this.onStartedToday,
    required this.onStartedEarlier,
    required this.onNotYet,
  });
  final int lateDays;
  final VoidCallback onStartedToday;
  final VoidCallback onStartedEarlier;
  final VoidCallback onNotYet;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(LdSpace.lg),
      decoration: BoxDecoration(
        color: Color.alphaBlend(LdColors.period.withValues(alpha: 0.10), scheme.surface),
        borderRadius: BorderRadius.circular(LdRadius.card),
        border: Border.all(color: LdColors.period.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Your period is ${days(lateDays)} late', style: LdType.title(scheme.onSurface).copyWith(fontSize: 18)),
          const SizedBox(height: LdSpace.xs),
          Text(
            'Cycles often shift by a few days. Some people find stress, travel or illness plays a part. Has it started?',
            style: LdType.body(scheme.onSurfaceVariant).copyWith(fontSize: 14),
          ),
          const SizedBox(height: LdSpace.md),
          Wrap(
            spacing: LdSpace.sm,
            runSpacing: LdSpace.sm,
            children: [
              FilledButton(onPressed: onStartedToday, child: const Text('It started today')),
              OutlinedButton(onPressed: onStartedEarlier, child: const Text('Started earlier')),
              TextButton(onPressed: onNotYet, child: const Text('Not yet')),
            ],
          ),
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
                  if (cycle.phaseLabel != null) Chip(label: Text('${cycle.phaseLabel} phase')),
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
  const _CycleGlass({
    required this.cycle,
    required this.today,
    required this.moon,
    required this.dark,
    required this.onMoonTap,
  });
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
        if (c.phaseLabel != null) '${c.phaseLabel} phase',
        if (c.fertile) 'Fertile window',
        // A logged period day is not an estimate.
        if (c.phaseLabel != null && !c.onPeriod) 'Estimated',
      ].join(' · ');
      summary = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: LdType.label(soft)),
          AnimatedValueText(number, style: LdType.number(ink)),
          if (detail.isNotEmpty) ...[const SizedBox(height: LdSpace.xs), Text(detail, style: LdType.body(ink))],
        ],
      );
    }

    // A plain tint, not a live blur: blurring the animated scene behind it
    // cost a full extra render pass on every frame and made scrolling stutter.
    return Container(
      padding: const EdgeInsets.all(LdSpace.lg),
      decoration: BoxDecoration(
        color: (dark ? const Color(0xFF10162A) : LdColors.cream).withValues(alpha: dark ? 0.84 : 0.88),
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
      child: PressScale(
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
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.onSurface, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Row(
      children: [
        action(
          onPeriod ? Icons.close : Icons.water_drop_outlined,
          onPeriod ? 'Not a period day' : 'Period today',
          LdColors.period,
          onTogglePeriod,
        ),
        const SizedBox(width: LdSpace.sm),
        action(Icons.edit_note, 'Log today', LdColors.deepBotanical, onLog),
      ],
    );
  }
}

class _PhaseCardView extends StatelessWidget {
  const _PhaseCardView({required this.card, required this.liked, required this.onLike, required this.onHide});
  final PhaseCard card;
  final bool liked;
  final VoidCallback onLike;
  final VoidCallback onHide;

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
          Row(
            children: [
              IconButton(
                tooltip: liked ? 'Marked useful' : 'Useful',
                isSelected: liked,
                visualDensity: VisualDensity.compact,
                onPressed: onLike,
                icon: const Icon(Icons.favorite_border, size: 20),
                selectedIcon: Icon(Icons.favorite, size: 20, color: tint),
              ),
              // No Spacer: it would take half the row and cut the label short.
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: LdSpace.sm)),
                    onPressed: onHide,
                    child: const Text('Not for me', maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One note from [todayInsights], with "Log" for patterns and "Hide".
class _InsightCard extends StatelessWidget {
  const _InsightCard({required this.insight, required this.onHide, this.onLog});
  final TodayInsight insight;
  final VoidCallback onHide;
  final VoidCallback? onLog;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final i = insight;
    final (icon, color) = switch (i.kind) {
      TodayInsightKind.periodLength => (Icons.water_drop_outlined, periodColor),
      TodayInsightKind.lastCycle => (Icons.autorenew, scheme.primary),
      TodayInsightKind.pattern => (optionIcon(i.category!, i.key!) ?? categoryIcon(i.category!), scheme.primary),
    };
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(LdSpace.lg, LdSpace.md, LdSpace.sm, LdSpace.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(icon, color: color, size: 22),
                ),
                const SizedBox(width: LdSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(i.title, style: text.titleSmall),
                      const SizedBox(height: LdSpace.xs),
                      Text(i.body, style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: onHide, child: const Text('Hide')),
                if (onLog != null)
                  Flexible(
                    child: TextButton.icon(
                      onPressed: onLog,
                      icon: const Icon(Icons.add, size: 18),
                      label: Text('Log ${i.label} today', maxLines: 1, overflow: TextOverflow.ellipsis),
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

class _PredictionCard extends StatelessWidget {
  const _PredictionCard({
    required this.prediction,
    required this.today,
    required this.onPeriod,
    required this.goal,
    this.lateShown = false,
  });

  final Prediction prediction;
  final LocalDate today;
  final bool onPeriod;
  final Goal goal;

  /// The late banner is on screen, so a "Period is N days late" row would repeat it.
  final bool lateShown;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = prediction;
    final next = p.next;
    final untilNext = next.start.daysSince(today);
    // Empty on the pill: no fertile-window row.
    final window = p.windows.isEmpty
        ? null
        : p.windows.firstWhere((w) => !w.end.isBefore(today), orElse: () => p.windows.last);

    final rows = <(IconData, Color, String, String?)>[
      if (!onPeriod && !(lateShown && p.lateDays > 0))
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
      else if (onPeriod)
        (
          Icons.water_drop_outlined,
          periodColor,
          'Next period around ${formatShort(next.start)}',
          '± ${days(p.spread)}',
        ),
      if (window != null)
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
      if (window == null) 'The pill usually stops ovulation, so fertile-window estimates are off while you track it.',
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
              Padding(
                padding: const EdgeInsets.only(top: LdSpace.xs),
                child: Text(n, style: text.bodySmall),
              ),
          ],
        ),
      ),
    );
  }
}
