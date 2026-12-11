import 'moon.dart';

/// Traditional (spiritual / folk-astrological) names for where in the lunar
/// month a period begins. These are interpretations, not physiology: there
/// is no established evidence that menstrual timing follows the Moon, and no
/// alignment is better or worse than another.
enum LunarAlignment {
  white(
    'White Moon cycle',
    'Your period began near the New Moon. Traditionally linked with turning '
        'inward during the dark moon and outward energy towards the full moon.',
  ),
  red(
    'Red Moon cycle',
    'Your period began near the Full Moon. Traditionally associated with '
        'creativity, intuition and looking inward while the moon is bright.',
  ),
  pink(
    'Pink Moon cycle',
    'Your period began while the Moon was waxing. Some traditions see this as '
        'a transition between the white and red cycles.',
  ),
  purple(
    'Purple Moon cycle',
    'Your period began while the Moon was waning. Some traditions see this as '
        'a time of change and moving between cycles.',
  );

  const LunarAlignment(this.label, this.meaning);
  final String label;
  final String meaning;

  static const disclaimer =
      'A traditional interpretation, not a scientific finding. Cycles naturally '
      'drift against the 29.5-day lunar month, so alignment changes over time.';

  /// Alignment for a period that started on [periodStartLocal] (local date).
  static LunarAlignment forPeriodStart(DateTime periodStartLocal) {
    final noon = DateTime(
      periodStartLocal.year,
      periodStartLocal.month,
      periodStartLocal.day,
      12,
    );
    return fromElongation(Astro.elongation(noon));
  }

  /// Within ±45° (~3.7 days) of new → white; of full → red.
  static LunarAlignment fromElongation(double e) {
    final x = e % 360;
    if (x < 45 || x >= 315) return LunarAlignment.white;
    if (x >= 135 && x < 225) return LunarAlignment.red;
    return x < 180 ? LunarAlignment.pink : LunarAlignment.purple;
  }
}
