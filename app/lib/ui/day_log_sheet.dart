import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';
import '../data/providers.dart';
import '../data/repositories.dart';
import '../domain/categories.dart';
import '../domain/period_ranges.dart';
import 'design/motion.dart';
import 'design/option_icons.dart';
import 'design/tokens.dart';
import 'theme.dart';

Future<void> showDayLogSheet(BuildContext context, LocalDate day) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DayLogSheet(day: day),
    );

/// Sections shown open by default; the rest sit under their header until
/// tapped (or open by themselves when something is logged in them).
const _primary = {Category.flow, Category.symptom, Category.mood, Category.feeling};

class DayLogSheet extends ConsumerStatefulWidget {
  const DayLogSheet({super.key, required this.day});
  final LocalDate day;

  @override
  ConsumerState<DayLogSheet> createState() => _DayLogSheetState();
}

class _DayLogSheetState extends ConsumerState<DayLogSheet> {
  late LocalDate _day = widget.day;
  int _direction = 0;

  /// Option order per category, most used first. Taken once so chips don't
  /// jump around while you tap them.
  Map<Category, List<CategoryOption>>? _order;

  void _go(int delta) {
    final next = _day.addDays(delta);
    if (next.isAfter(ref.read(todayProvider))) return;
    LdHaptics.select();
    setState(() {
      _direction = delta;
      _day = next;
    });
  }

  Map<Category, List<CategoryOption>> _computeOrder(Map<int, Map<Category, Set<String>>> logs) {
    final counts = <(Category, String), int>{};
    for (final day in logs.values) {
      for (final MapEntry(key: c, value: vs) in day.entries) {
        for (final v in vs) {
          counts[(c, v)] = (counts[(c, v)] ?? 0) + 1;
        }
      }
    }
    return {
      for (final MapEntry(key: c, value: opts) in categoryOptions.entries)
        // Flow keeps its natural light -> heavy order.
        c: c == Category.flow
            ? opts
            : ([...opts.indexed]..sort((a, b) {
                    final d = (counts[(c, b.$2.key)] ?? 0).compareTo(counts[(c, a.$2.key)] ?? 0);
                    return d != 0 ? d : a.$1.compareTo(b.$1);
                  }))
                .map((e) => e.$2)
                .toList(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final logs = ref.watch(recentLogsProvider).value;
    if (logs != null) _order ??= _computeOrder(logs);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final periods = ref.watch(periodsProvider).value ?? const [];
    final starts = [for (final p in PeriodRanges.sorted(periods)) if (!p.start.isAfter(_day)) p.start];
    final cycleDay = starts.isEmpty ? null : _day.daysSince(starts.last) + 1;
    final canNext = _day.isBefore(today);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: LdSpace.sm),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Previous day',
                  onPressed: () => _go(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Column(
                      children: [
                        Text(
                          _day == today ? 'Today' : formatLong(_day),
                          style: text.titleMedium,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          [
                            if (_day == today) formatShort(_day),
                            if (cycleDay != null) 'Cycle day $cycleDay',
                          ].join(' · '),
                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next day',
                  onPressed: canNext ? () => _go(1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
          Flexible(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragEnd: (d) {
                final v = d.primaryVelocity ?? 0;
                if (v.abs() < 300) return;
                _go(v > 0 ? -1 : 1);
              },
              child: AnimatedSwitcher(
                duration: LdMotion.of(context, LdMotion.medium),
                reverseDuration: LdMotion.of(context, LdMotion.fast),
                switchInCurve: LdMotion.curve,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topCenter,
                  // The day sliding out must not take taps meant for the new one.
                  children: [for (final p in previous) IgnorePointer(child: p), ?current],
                ),
                transitionBuilder: (child, anim) {
                  final incoming = child.key == ValueKey(_day.epochDay);
                  final dx = (incoming ? 1 : -1) * _direction * 0.08;
                  return FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween(begin: Offset(dx, 0), end: Offset.zero).animate(anim),
                      child: child,
                    ),
                  );
                },
                child: _DayBody(
                  key: ValueKey(_day.epochDay),
                  day: _day,
                  order: _order ?? categoryOptions,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayBody extends ConsumerStatefulWidget {
  const _DayBody({super.key, required this.day, required this.order});
  final LocalDate day;
  final Map<Category, List<CategoryOption>> order;

  @override
  ConsumerState<_DayBody> createState() => _DayBodyState();
}

class _DayBodyState extends ConsumerState<_DayBody> {
  final _open = <Category>{};

  @override
  Widget build(BuildContext context) {
    final log = ref.watch(dayLogProvider(widget.day)).value;
    final periods = ref.watch(periodsProvider).value ?? const [];
    final settings = ref.watch(settingsProvider).value;
    final goal = settings?.goal;
    final tags = settings?.customTags ?? const <CustomTag>[];
    final isPeriod = PeriodRanges.isPeriodDay(periods, widget.day);
    final pillOn = settings?.pillPack != null;
    final scheme = Theme.of(context).colorScheme;
    if (log == null) {
      return const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()));
    }

    bool isOpen(Category c) =>
        _open.contains(c) ||
        log.of(c).isNotEmpty ||
        _primary.contains(c) ||
        ((c == Category.ovulationTest || c == Category.temperature) && goal == Goal.conceive) ||
        (c == Category.tag && tags.isNotEmpty) ||
        (c == Category.pill && pillOn);

    final sections = [
      Category.flow,
      Category.symptom,
      Category.mood,
      Category.feeling,
      if (pillOn) Category.pill,
      Category.tag,
      Category.discharge,
      Category.ovulationTest,
      Category.temperature,
      Category.sex,
      if (!pillOn) Category.pill,
    ];

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          LdSpace.xl, LdSpace.sm, LdSpace.xl, LdSpace.xl + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            color: isPeriod
                ? LdColors.period.withValues(alpha: scheme.brightness == Brightness.dark ? 0.28 : 0.14)
                : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(LdRadius.chip),
            child: SwitchListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(LdRadius.chip)),
              secondary: Icon(isPeriod ? Icons.water_drop : Icons.water_drop_outlined, color: periodColor),
              title: const Text('Period day'),
              subtitle: Text(isPeriod ? 'Marked as a period day' : 'Turn on if you are bleeding'),
              value: isPeriod,
              activeThumbColor: periodColor,
              onChanged: (_) {
                LdHaptics.confirm();
                ref.read(periodRepositoryProvider).toggleDay(widget.day);
              },
            ),
          ),
          for (final c in sections)
              _Section(
                category: c,
                open: isOpen(c),
                count: c == Category.tag
                    ? log.of(c).where((id) => tags.any((t) => t.id == id)).length
                    : log.of(c).length,
                onToggle: () => setState(() => _open.contains(c) ? _open.remove(c) : _open.add(c)),
                hint: c == Category.flow && !isPeriod ? 'Spotting can happen outside a period.' : null,
                child: c == Category.tag
                    ? _TagChips(day: widget.day, tags: tags, selected: log.of(c))
                    : c == Category.temperature
                    // Waits for settings so the unit doesn't flip °C to °F.
                    ? switch (ref.watch(settingsProvider).value) {
                        final settings? => _TemperatureField(
                            key: ValueKey(widget.day.epochDay),
                            day: widget.day,
                            celsius: double.tryParse(log.of(c).firstOrNull ?? ''),
                            fahrenheit: settings.fahrenheit,
                          ),
                        null => const SizedBox(height: 56),
                      }
                    : _Chips(
                  day: widget.day,
                  category: c,
                  options: c == Category.flow && !isPeriod
                      ? [
                          for (final o in widget.order[c]!)
                            if (o.key == 'spotting' || log.of(c).contains(o.key)) o,
                        ]
                      : widget.order[c]!,
                  log: log,
                  isPeriod: isPeriod,
                ),
              ),
          const SizedBox(height: LdSpace.lg),
          _NoteField(day: widget.day, initial: log.note ?? ''),
          const SizedBox(height: LdSpace.sm),
          Row(
            children: [
              Icon(Icons.lock_outline, size: 14, color: scheme.onSurfaceVariant),
              const SizedBox(width: LdSpace.xs),
              Expanded(
                child: Text(
                  'Saved as you tap, encrypted on this device.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.category,
    required this.open,
    required this.count,
    required this.onToggle,
    required this.child,
    this.hint,
  });

  final Category category;
  final bool open;
  final int count;
  final VoidCallback onToggle;
  final Widget child;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final collapsible = !_primary.contains(category);
    final header = Row(
      children: [
        Icon(categoryIcon(category), size: 20, color: scheme.onSurfaceVariant),
        const SizedBox(width: LdSpace.sm),
        Expanded(child: Text(category.label, style: text.titleSmall)),
        if (count > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text('$count', style: text.labelSmall?.copyWith(color: scheme.onSecondaryContainer)),
          ),
        if (collapsible)
          AnimatedRotation(
            turns: open ? 0.5 : 0,
            duration: LdMotion.of(context, LdMotion.fast),
            child: Icon(Icons.expand_more, color: scheme.onSurfaceVariant),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: LdSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (collapsible)
            Semantics(
              button: true,
              expanded: open,
              child: InkWell(
                borderRadius: BorderRadius.circular(LdRadius.chip),
                onTap: onToggle,
                child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: header),
              ),
            )
          else
            Semantics(header: true, child: header),
          LdAnimatedSize(
            child: !open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: LdSpace.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (hint != null) ...[
                          Text(hint!, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                          const SizedBox(height: LdSpace.xs),
                        ],
                        child,
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Chips extends ConsumerWidget {
  const _Chips({
    required this.day,
    required this.category,
    required this.options,
    required this.log,
    required this.isPeriod,
  });

  final LocalDate day;
  final Category category;
  final List<CategoryOption> options;
  final DayLog log;
  final bool isPeriod;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = log.of(category);
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final tint = switch (category) {
      Category.flow => LdColors.period,
      Category.mood => LdColors.lavender,
      Category.feeling => LdColors.riverSlate,
      Category.symptom => LdColors.amber,
      _ => LdColors.sage,
    };
    return Wrap(
      spacing: LdSpace.sm,
      runSpacing: LdSpace.xs,
      children: [
        for (final o in options)
          FilterChip(
            avatar: _avatar(o, scheme.onSurfaceVariant),
            label: Text(o.label),
            selected: selected.contains(o.key),
            selectedColor: tint.withValues(alpha: dark ? 0.38 : 0.22),
            onSelected: (on) {
              LdHaptics.select();
              final next = category.single
                  ? (on ? {o.key} : <String>{})
                  : (on ? {...selected, o.key} : ({...selected}..remove(o.key)));
              ref.read(entryRepositoryProvider).setValues(day, category, next);
              // Logging real flow implies a period day.
              if (category == Category.flow && on && !isPeriod && periodFlowKeys.contains(o.key)) {
                ref.read(periodRepositoryProvider).markDay(day);
              }
            },
          ),
      ],
    );
  }

  Widget? _avatar(CategoryOption o, Color color) {
    if (category == Category.flow && flowDrops(o.key) > 0) {
      final n = flowDrops(o.key);
      return SizedBox(
        width: 18,
        height: 18,
        child: Stack(
          children: [
            for (var i = 0; i < n; i++)
              Positioned(
                left: n == 1 ? 3 : i * (12 / (n - 1)) - 1,
                top: n == 1 ? 3 : (i.isEven ? 0 : 5),
                child: Icon(Icons.water_drop, size: n == 1 ? 12 : 10, color: LdColors.period),
              ),
          ],
        ),
      );
    }
    final icon = optionIcon(category, o.key);
    return icon == null ? null : Icon(icon, size: 18, color: color);
  }
}

class _NoteField extends ConsumerStatefulWidget {
  const _NoteField({required this.day, required this.initial});
  final LocalDate day;
  final String initial;

  @override
  ConsumerState<_NoteField> createState() => _NoteFieldState();
}

class _NoteFieldState extends ConsumerState<_NoteField> {
  late final _controller = TextEditingController(text: widget.initial);
  late final EntryRepository _repo = ref.read(entryRepositoryProvider);
  Timer? _debounce;
  late String _saved = widget.initial;

  void _save() {
    _debounce?.cancel();
    final value = _controller.text.trim();
    if (value == _saved) return;
    _saved = value;
    _repo.setNote(widget.day, value);
  }

  @override
  void dispose() {
    _save();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _controller,
        minLines: 2,
        maxLines: 5,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Note',
          hintText: 'Anything else about today',
          prefixIcon: Icon(Icons.edit_note),
          border: OutlineInputBorder(),
        ),
        onChanged: (_) {
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 600), _save);
        },
      );
}

/// Basal temperature for the day: type it, step it by a tenth, or clear it.
/// Stored in Celsius; shown in the chosen unit, which can be switched here.
class _TemperatureField extends ConsumerStatefulWidget {
  const _TemperatureField({super.key, required this.day, required this.celsius, required this.fahrenheit});
  final LocalDate day;
  final double? celsius;
  final bool fahrenheit;

  @override
  ConsumerState<_TemperatureField> createState() => _TemperatureFieldState();
}

class _TemperatureFieldState extends ConsumerState<_TemperatureField> {
  late final _controller = TextEditingController(text: _display(widget.celsius));
  final _focus = FocusNode();
  String? _error;

  String _display(double? c) =>
      c == null ? '' : (widget.fahrenheit ? cToF(c).toStringAsFixed(1) : c.toStringAsFixed(2));

  @override
  void didUpdateWidget(_TemperatureField old) {
    super.didUpdateWidget(old);
    // A new unit always redraws; a changed value only when not mid-typing
    // (e.g. a sync update arriving while the field has focus).
    if (old.fahrenheit != widget.fahrenheit) {
      _controller.text = _display(widget.celsius);
      _error = null;
    } else if (old.celsius != widget.celsius && !_focus.hasFocus) {
      _controller.text = _display(widget.celsius);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save(double? celsius) {
    final repo = ref.read(entryRepositoryProvider);
    if (celsius == null) {
      repo.setValues(widget.day, Category.temperature, const {});
      setState(() => _error = null);
      return;
    }
    // isFinite: double.tryParse accepts 'NaN' and 'Infinity'.
    if (!celsius.isFinite || celsius < minTemperatureC || celsius > maxTemperatureC) {
      setState(() => _error = widget.fahrenheit ? 'Use a value between 93.2 and 107.6 °F' : 'Use a value between 34 and 42 °C');
      return;
    }
    setState(() => _error = null);
    LdHaptics.select();
    repo.setValues(widget.day, Category.temperature, {temperatureKey(celsius)});
  }

  void _submit() {
    final raw = _controller.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) return _save(null);
    final v = double.tryParse(raw);
    if (v == null) {
      setState(() => _error = 'Enter a number, like ${widget.fahrenheit ? '97.7' : '36.50'}');
      return;
    }
    _save(widget.fahrenheit ? fToC(v) : v);
  }

  void _step(int dir) {
    // A tenth of a degree in the shown unit.
    final base = widget.celsius ?? (widget.fahrenheit ? fToC(97.7) : 36.5);
    final shown = widget.fahrenheit ? cToF(base) : base;
    final next = ((shown * 10).round() + (widget.celsius == null ? 0 : dir)) / 10;
    _save(widget.fahrenheit ? fToC(next) : next);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final unit = widget.fahrenheit ? '°F' : '°C';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconButton.outlined(
              tooltip: 'Lower by 0.1',
              onPressed: widget.celsius == null ? null : () => _step(-1),
              icon: const Icon(Icons.remove),
            ),
            const SizedBox(width: LdSpace.sm),
            Expanded(
              child: TextField(
                controller: _controller,
                focusNode: _focus,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.done,
                textAlign: TextAlign.center,
                decoration: InputDecoration(
                  labelText: 'Temperature',
                  suffixText: unit,
                  errorText: _error,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _submit(),
                onTapOutside: (_) {
                  FocusScope.of(context).unfocus();
                  if (_controller.text.trim() != _display(widget.celsius)) _submit();
                },
              ),
            ),
            const SizedBox(width: LdSpace.sm),
            IconButton.outlined(
              tooltip: widget.celsius == null ? 'Add a typical value' : 'Raise by 0.1',
              onPressed: () => _step(1),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        const SizedBox(height: LdSpace.xs),
        Row(
          children: [
            Expanded(
              child: Text(
                'Best taken at the same time each morning, before getting up.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: false, label: Text('°C')),
                ButtonSegment(value: true, label: Text('°F')),
              ],
              selected: {widget.fahrenheit},
              onSelectionChanged: (v) {
                LdHaptics.select();
                ref.read(settingsRepositoryProvider).setAll({'temp_unit': v.first ? 'f' : 'c'});
              },
            ),
          ],
        ),
        if (widget.celsius != null)
          TextButton.icon(
            onPressed: () {
              _controller.clear();
              _save(null);
            },
            icon: const Icon(Icons.close, size: 18),
            label: const Text('Clear temperature'),
          ),
      ],
    );
  }
}

/// The user's own tags: tap to log, long-press to rename or delete, and a
/// chip at the end to make a new one.
class _TagChips extends ConsumerWidget {
  const _TagChips({required this.day, required this.tags, required this.selected});
  final LocalDate day;
  final List<CustomTag> tags;
  final Set<String> selected;

  Future<void> _saveTags(WidgetRef ref, List<CustomTag> next) => ref
      .read(settingsRepositoryProvider)
      .setAll({'custom_tags': jsonEncode([for (final t in next) t.toJson()])});

  Future<String?> _askName(BuildContext context, {String initial = '', required String title}) =>
      showDialog<String>(
        context: context,
        builder: (_) => _TagNameDialog(
          title: title,
          initial: initial,
          taken: {for (final t in tags) if (t.label != initial) t.label.toLowerCase()},
        ),
      );

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final name = await _askName(context, title: 'New tag');
    if (name == null) return;
    final id = 't${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    await _saveTags(ref, [...tags, CustomTag(id, name)]);
    // Log it for this day straight away: that's why it was made.
    await ref.read(entryRepositoryProvider).setValues(day, Category.tag, {...selected, id});
    LdHaptics.confirm();
  }

  Future<void> _manage(BuildContext context, WidgetRef ref, CustomTag tag) async {
    LdHaptics.select();
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(tag.label, style: Theme.of(context).textTheme.titleMedium)),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename'),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete tag'),
              subtitle: const Text('It disappears from every day it was logged on'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    if (action == 'rename') {
      final name = await _askName(context, initial: tag.label, title: 'Rename tag');
      if (name == null) return;
      await _saveTags(ref, [for (final t in tags) t.id == tag.id ? CustomTag(t.id, name) : t]);
    } else if (action == 'delete') {
      final messenger = ScaffoldMessenger.maybeOf(context);
      final before = tags;
      await _saveTags(ref, [for (final t in tags) if (t.id != tag.id) t]);
      messenger?.showSnackBar(SnackBar(
        content: Text('Deleted "${tag.label}"'),
        action: SnackBarAction(label: 'Undo', onPressed: () => _saveTags(ref, before)),
      ));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tags.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: LdSpace.xs),
            child: Text(
              'Track anything else: coffee, exercise, travel, a medicine.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        Wrap(
          spacing: LdSpace.sm,
          runSpacing: LdSpace.xs,
          children: [
            for (final t in tags)
              Semantics(
                onLongPressHint: 'Rename or delete',
                child: GestureDetector(
                  onLongPress: () => _manage(context, ref, t),
                  onSecondaryTap: () => _manage(context, ref, t),
                  child: FilterChip(
                    avatar: Icon(Icons.sell_outlined, size: 18, color: scheme.onSurfaceVariant),
                    label: Text(t.label),
                    selected: selected.contains(t.id),
                    selectedColor: LdColors.moss.withValues(alpha: dark ? 0.38 : 0.22),
                    onSelected: (on) {
                      LdHaptics.select();
                      ref.read(entryRepositoryProvider).setValues(
                            day,
                            Category.tag,
                            on ? {...selected, t.id} : ({...selected}..remove(t.id)),
                          );
                    },
                  ),
                ),
              ),
            if (tags.length < CustomTag.maxCount)
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('New tag'),
                onPressed: () => _create(context, ref),
              ),
          ],
        ),
        if (tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: LdSpace.xs),
            child: Text(
              'Press and hold a tag to rename or delete it.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

class _TagNameDialog extends StatefulWidget {
  const _TagNameDialog({required this.title, required this.initial, required this.taken});
  final String title;
  final String initial;

  /// Other tags' names, lower-cased.
  final Set<String> taken;

  @override
  State<_TagNameDialog> createState() => _TagNameDialogState();
}

class _TagNameDialogState extends State<_TagNameDialog> {
  // Owned here so it lives exactly as long as the dialog, exit animation included.
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) return setState(() => _error = 'Give it a name');
    if (widget.taken.contains(name.toLowerCase())) return setState(() => _error = 'You already have that tag');
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: CustomTag.maxLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: 'e.g. Coffee, Ran, Travel', errorText: _error),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _submit, child: const Text('Save')),
        ],
      );
}
