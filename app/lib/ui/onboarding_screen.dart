import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';
import '../data/providers.dart';
import '../data/repositories.dart';
import 'theme.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  Goal _goal = Goal.track;
  LocalDate? _lastStart;
  int _cycle = 28;
  int _period = 5;
  bool _saving = false;

  Future<void> _pickDate() async {
    final today = LocalDate.today();
    final picked = await showDatePicker(
      context: context,
      initialDate: (_lastStart ?? today).toDateTime().toLocal(),
      firstDate: today.addDays(-365).toDateTime().toLocal(),
      lastDate: today.toDateTime().toLocal(),
      helpText: 'First day of your last period',
    );
    if (picked != null) setState(() => _lastStart = LocalDate.fromDateTime(picked));
  }

  Future<void> _finish() async {
    setState(() => _saving = true);
    final start = _lastStart;
    if (start != null) {
      final today = LocalDate.today();
      final end = start.addDays(_period - 1);
      await ref
          .read(periodRepositoryProvider)
          .addRange(start, end.isAfter(today) ? today : end);
    }
    await ref.read(settingsRepositoryProvider).setAll({
      'goal': _goal.name,
      'cycle_length': '$_cycle',
      'period_length': '$_period',
      'onboarded': 'true',
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const goals = {
      Goal.track: 'Track my cycle',
      Goal.conceive: 'Get pregnant',
      Goal.avoid: 'Avoid pregnancy',
    };
    return Scaffold(
      // Kept in reach of the thumb whatever the screen height.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: _saving ? null : _finish,
            child: const Text('Get started'),
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text('Welcome to Lil Dipper', style: text.headlineMedium),
            const SizedBox(height: 8),
            Text(
              'Everything stays on this device unless you turn on encrypted sync. No account needed, no tracking.',
              style: text.bodyLarge,
            ),
            const SizedBox(height: 32),
            Text('What is your goal?', style: text.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in goals.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _goal == e.key,
                    onSelected: (_) => setState(() => _goal = e.key),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            Card.outlined(
              child: ListTile(
                title: const Text('When did your last period start?'),
                subtitle: Text(_lastStart == null ? 'Tap to choose (optional)' : formatLong(_lastStart!)),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: _pickDate,
              ),
            ),
            const SizedBox(height: 16),
            _NumberRow(
              label: 'Usual cycle length',
              value: _cycle,
              min: 15,
              max: 60,
              onChanged: (v) => setState(() => _cycle = v),
            ),
            _NumberRow(
              label: 'Usual period length',
              value: _period,
              min: 1,
              max: 14,
              onChanged: (v) => setState(() => _period = v),
            ),
            const SizedBox(height: 24),
            Text(
              'Lil Dipper is not a medical device and not a method of contraception. '
              'Predictions are estimates based on what you log.',
              style: text.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _NumberRow extends StatelessWidget {
  const _NumberRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Decrease $label',
            icon: const Icon(Icons.remove),
            onPressed: value > min ? () => onChanged(value - 1) : null,
          ),
          SizedBox(
            width: 64,
            child: Text(days(value), textAlign: TextAlign.center),
          ),
          IconButton(
            tooltip: 'Increase $label',
            icon: const Icon(Icons.add),
            onPressed: value < max ? () => onChanged(value + 1) : null,
          ),
        ],
      ),
    );
  }
}
