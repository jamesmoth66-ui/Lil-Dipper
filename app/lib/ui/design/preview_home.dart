import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/astro/lunar_alignment.dart';
import '../../domain/astro/moon.dart';
import '../../domain/cycle_phase.dart';
import '../willow/willow_painter.dart';
import '../willow/willow_view.dart';
import 'phase_content.dart';
import 'tokens.dart';

/// Design preview of the proposed home screen (Phase 3). Uses real lunar
/// data for today and sample cycle data; not wired to the database.
class PreviewHome extends StatefulWidget {
  const PreviewHome({super.key, this.initialPhase = CyclePhase.ovulation});
  final CyclePhase initialPhase;

  @override
  State<PreviewHome> createState() => _PreviewHomeState();
}

class _PreviewHomeState extends State<PreviewHome> {
  late CyclePhase _phase = widget.initialPhase;
  Atmosphere _atmosphere = Atmosphere.still;
  final _willow = WillowController();
  late final MoonDay _moon = MoonDay.forLocalDay(DateTime.now());
  int _tab = 0;

  static const _sampleDay = {
    CyclePhase.menstrual: 2,
    CyclePhase.follicular: 8,
    CyclePhase.ovulation: 14,
    CyclePhase.luteal: 22,
  };

  bool get _darkScene => _phase == CyclePhase.menstrual;

  void _logged(String what) {
    _willow.dropLeaf();
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text('$what logged'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final heroInk = _darkScene ? LdColors.inkDark : LdColors.inkLight;
    final day = _sampleDay[_phase]!;
    final height = MediaQuery.sizeOf(context).height;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Status-bar icons follow the scene: light on night skies.
      value: _darkScene
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height: height * 0.56,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    WillowView(
                      season: _phase.index.toDouble(),
                      moonElongation: _moon.elongation,
                      atmosphere: _atmosphere,
                      controller: _willow,
                      onMoonTap: () => _showMoon(context, day),
                      semanticLabel:
                          'Willow in ${_phase.season.toLowerCase()}, ${_phase.label} phase. ${_moon.phase.label}.',
                    ),
                    SafeArea(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: LdSpace.lg,
                            vertical: LdSpace.sm,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Lil Dipper',
                                  style: LdType.title(heroInk)
                                      .copyWith(fontSize: 18),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Settings',
                                onPressed: () {},
                                icon: Icon(Icons.tune, color: heroInk),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: LdSpace.lg,
                      right: LdSpace.lg,
                      bottom: LdSpace.lg,
                      child: _CycleGlass(
                        day: day,
                        phase: _phase,
                        moon: _moon,
                        dark: _darkScene,
                        onMoonTap: () => _showMoon(context, day),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                LdSpace.lg,
                LdSpace.lg,
                LdSpace.lg,
                LdSpace.sm,
              ),
              sliver: SliverToBoxAdapter(child: _QuickLog(onLogged: _logged)),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: MediaQuery.textScalerOf(context).scale(150) + 24,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: LdSpace.lg),
                  children: [
                    for (final c in phaseCards[_phase]!)
                      _PhaseCardView(card: c),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                LdSpace.lg,
                LdSpace.lg,
                LdSpace.lg,
                LdSpace.xs,
              ),
              sliver: SliverToBoxAdapter(
                child: Text(
                  'HOW DOES TODAY FEEL?',
                  style: LdType.label(scheme.onSurfaceVariant),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: LdSpace.lg),
                child: Row(
                  children: [
                    for (final a in Atmosphere.values)
                      Padding(
                        padding: const EdgeInsets.only(right: LdSpace.sm),
                        child: ChoiceChip(
                          label: Text(a.label),
                          tooltip: a.feeling,
                          selected: _atmosphere == a,
                          onSelected: (_) => setState(() => _atmosphere = a),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.all(LdSpace.lg),
              sliver: SliverToBoxAdapter(
                child: _PreviewControls(
                  phase: _phase,
                  onPhase: (p) => setState(() => _phase = p),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.spa_outlined),
              selectedIcon: Icon(Icons.spa),
              label: 'Today',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              selectedIcon: Icon(Icons.calendar_month),
              label: 'Calendar',
            ),
            NavigationDestination(
              icon: Icon(Icons.nightlight_outlined),
              selectedIcon: Icon(Icons.nightlight),
              label: 'Moon',
            ),
            NavigationDestination(
              icon: Icon(Icons.edit_note_outlined),
              selectedIcon: Icon(Icons.edit_note),
              label: 'Journal',
            ),
            NavigationDestination(
              icon: Icon(Icons.insights_outlined),
              selectedIcon: Icon(Icons.insights),
              label: 'Insights',
            ),
          ],
        ),
      ),
    );
  }

  void _showMoon(BuildContext context, int day) {
    final lastPeriodStart = DateTime.now().subtract(Duration(days: day - 1));
    final alignment = LunarAlignment.forPeriodStart(lastPeriodStart);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(LdRadius.sheet),
        ),
      ),
      builder: (context) {
        final ink = Theme.of(context).colorScheme.onSurface;
        final soft = Theme.of(context).colorScheme.onSurfaceVariant;
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            LdSpace.xl,
            0,
            LdSpace.xl,
            LdSpace.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('TONIGHT', style: LdType.label(soft)),
              const SizedBox(height: LdSpace.xs),
              Text(_moon.phase.label, style: LdType.display(ink)),
              const SizedBox(height: LdSpace.md),
              Wrap(
                spacing: LdSpace.sm,
                runSpacing: LdSpace.sm,
                children: [
                  _Fact('${(_moon.illumination * 100).round()}% lit'),
                  _Fact('Moon in ${_moon.sign.label}'),
                  _Fact('Cycle day $day'),
                  _Fact('${_phase.label} phase'),
                ],
              ),
              const SizedBox(height: LdSpace.xl),
              Text(alignment.label, style: LdType.title(ink)),
              const SizedBox(height: LdSpace.xs),
              Text(alignment.meaning, style: LdType.body(ink)),
              const SizedBox(height: LdSpace.sm),
              Text(
                LunarAlignment.disclaimer,
                style: LdType.body(soft).copyWith(fontSize: 13),
              ),
              const SizedBox(height: LdSpace.xl),
              Text('REFLECTION', style: LdType.label(soft)),
              const SizedBox(height: LdSpace.xs),
              Text(
                _moon.phase.isWaxing
                    ? 'The moon is growing. What would you like to build on?'
                    : 'What feels complete, and what can rest?',
                style: LdType.title(ink).copyWith(fontStyle: FontStyle.italic),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CycleGlass extends StatelessWidget {
  const _CycleGlass({
    required this.day,
    required this.phase,
    required this.moon,
    required this.dark,
    required this.onMoonTap,
  });
  final int day;
  final CyclePhase phase;
  final MoonDay moon;
  final bool dark;
  final VoidCallback onMoonTap;

  @override
  Widget build(BuildContext context) {
    final ink = dark ? LdColors.inkDark : LdColors.inkLight;
    final soft = ink.withValues(alpha: 0.75);
    return ClipRRect(
      borderRadius: BorderRadius.circular(LdRadius.card),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: const EdgeInsets.all(LdSpace.lg),
          decoration: BoxDecoration(
            color: (dark ? const Color(0xFF10162A) : LdColors.cream).withValues(
              alpha: dark ? 0.45 : 0.55,
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: dark ? 0.12 : 0.45),
            ),
            borderRadius: BorderRadius.circular(LdRadius.card),
          ),
          child: Flex(
            // Side by side normally; stacked when text is enlarged.
            direction: MediaQuery.textScalerOf(context).scale(1) > 1.3
                ? Axis.vertical
                : Axis.horizontal,
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            mainAxisSize: MediaQuery.textScalerOf(context).scale(1) > 1.3
                ? MainAxisSize.min
                : MainAxisSize.max,
            children: [
              Flexible(
                fit: FlexFit.loose,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('CYCLE DAY', style: LdType.label(soft)),
                    Text('$day', style: LdType.number(ink)),
                    const SizedBox(height: LdSpace.xs),
                    Text(
                      '${phase.label} phase · Estimated',
                      style: LdType.body(ink),
                    ),
                  ],
                ),
              ),
              Semantics(
                button: true,
                label: 'Moon details',
                child: InkWell(
                  onTap: onMoonTap,
                  borderRadius: BorderRadius.circular(LdRadius.chip),
                  child: Padding(
                    padding: const EdgeInsets.all(LdSpace.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.nightlight_round, color: ink, size: 20),
                        const SizedBox(height: LdSpace.xs),
                        Text(
                          moon.phase.label,
                          style: LdType.body(ink).copyWith(fontSize: 14),
                        ),
                        Text(
                          'Moon in ${moon.sign.label}',
                          style: LdType.body(soft).copyWith(fontSize: 13),
                        ),
                      ],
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
  const _QuickLog({required this.onLogged});
  final void Function(String) onLogged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget action(IconData icon, String label, Color tint) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: LdSpace.xs),
        child: Material(
          color: tint.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(LdRadius.chip),
          child: InkWell(
            borderRadius: BorderRadius.circular(LdRadius.chip),
            onTap: () => onLogged(label),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: LdSpace.md),
              child: Column(
                children: [
                  Icon(icon, color: tint),
                  const SizedBox(height: LdSpace.xs),
                  Text(
                    label,
                    style: TextStyle(color: scheme.onSurface, fontSize: 13),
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
        action(Icons.water_drop_outlined, 'Period', LdColors.period),
        action(Icons.healing_outlined, 'Symptom', LdColors.riverSlate),
        action(Icons.mood_outlined, 'Mood', LdColors.amber),
        action(Icons.edit_outlined, 'Note', LdColors.moss),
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
        border: Border.all(color: tint.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(card.kind.toUpperCase(), style: LdType.label(tint)),
          const SizedBox(height: LdSpace.sm),
          Text(
            card.title,
            style: LdType.title(scheme.onSurface).copyWith(fontSize: 18),
          ),
          const SizedBox(height: LdSpace.xs),
          Expanded(
            child: Text(
              card.body,
              style: LdType.body(scheme.onSurfaceVariant)
                  .copyWith(fontSize: 13.5),
              overflow: TextOverflow.fade,
            ),
          ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Chip(label: Text(text));
}

class _PreviewControls extends StatelessWidget {
  const _PreviewControls({required this.phase, required this.onPhase});
  final CyclePhase phase;
  final ValueChanged<CyclePhase> onPhase;

  @override
  Widget build(BuildContext context) {
    final soft = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('DESIGN PREVIEW · SAMPLE CYCLE DATA', style: LdType.label(soft)),
        const SizedBox(height: LdSpace.sm),
        SegmentedButton<CyclePhase>(
          showSelectedIcon: false,
          segments: [
            for (final p in CyclePhase.values)
              ButtonSegment(value: p, label: Text(p.season)),
          ],
          selected: {phase},
          onSelectionChanged: (s) => onPhase(s.first),
        ),
      ],
    );
  }
}
