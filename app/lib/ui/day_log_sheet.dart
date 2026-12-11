import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';
import '../data/providers.dart';
import '../data/repositories.dart';
import '../domain/categories.dart';
import '../domain/period_ranges.dart';
import 'theme.dart';

Future<void> showDayLogSheet(BuildContext context, LocalDate day) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DayLogSheet(day: day),
    );

class DayLogSheet extends ConsumerWidget {
  const DayLogSheet({super.key, required this.day});
  final LocalDate day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logAsync = ref.watch(dayLogProvider(day));
    final periods = ref.watch(periodsProvider).value ?? const [];
    final isPeriod = PeriodRanges.isPeriodDay(periods, day);
    final text = Theme.of(context).textTheme;

    final log = logAsync.value;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      child: log == null
          ? const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()))
          : SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(formatLong(day), style: text.titleLarge),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Period day'),
                    value: isPeriod,
                    activeThumbColor: periodColor,
                    onChanged: (_) => ref.read(periodRepositoryProvider).toggleDay(day),
                  ),
                  for (final c in Category.values)
                    if (c != Category.note) ...[
                      const SizedBox(height: 12),
                      Text(c.label, style: text.titleSmall),
                      const SizedBox(height: 6),
                      _Chips(day: day, category: c, log: log, isPeriod: isPeriod),
                    ],
                  const SizedBox(height: 16),
                  _NoteField(day: day, initial: log.note ?? ''),
                ],
              ),
            ),
    );
  }
}

class _Chips extends ConsumerWidget {
  const _Chips({
    required this.day,
    required this.category,
    required this.log,
    required this.isPeriod,
  });

  final LocalDate day;
  final Category category;
  final DayLog log;
  final bool isPeriod;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = log.of(category);
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final o in categoryOptions[category]!)
          FilterChip(
            label: Text(o.label),
            selected: selected.contains(o.key),
            onSelected: (on) {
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
          border: OutlineInputBorder(),
        ),
        onChanged: (_) {
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 600), _save);
        },
      );
}
