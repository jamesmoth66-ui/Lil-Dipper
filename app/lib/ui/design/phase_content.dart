import '../../domain/cycle_phase.dart';

/// Starter content for the Spiritual, Nourish and Ritual cards. Written to
/// be gentle and optional: suggestions, not prescriptions. Evidence for
/// phase-specific food or exercise rules is limited, so nutrition copy
/// stays general and nothing claims a hormonal effect.
class PhaseCard {
  const PhaseCard(this.id, this.kind, this.title, this.body);

  /// Stable id for "Useful" / "Not for me" preferences. Written out, not
  /// built from the title, so rewording a card keeps people's choices. (The
  /// first ids were `kind:title`; they stay as they were.)
  final String id;
  final String kind;
  final String title;
  final String body;
}

const phaseCards = <CyclePhase, List<PhaseCard>>{
  CyclePhase.menstrual: [
    PhaseCard(
      'Spiritual:Let something go',
      'Spiritual',
      'Let something go',
      'What are you ready to release this cycle? A line or two is enough.',
    ),
    PhaseCard(
      'Nourish:Warm, simple meals',
      'Nourish',
      'Warm, simple meals',
      'Iron-containing foods such as lentils, greens or red meat, with vitamin C to help absorption.',
    ),
    PhaseCard(
      'Ritual:Rest counts',
      'Ritual',
      'Rest counts',
      'Gentle stretching, a walk, or an early night, whatever feels right today.',
    ),
  ],
  CyclePhase.follicular: [
    PhaseCard(
      'Spiritual:Set an intention',
      'Spiritual',
      'Set an intention',
      'Name one small thing you would like to grow over the coming weeks.',
    ),
    PhaseCard(
      'Nourish:Variety on the plate',
      'Nourish',
      'Variety on the plate',
      'Mix colours and textures: fresh vegetables, whole grains, a source of protein.',
    ),
    PhaseCard(
      'Ritual:Try something new',
      'Ritual',
      'Try something new',
      'A new route, class or recipe. Notice how your energy feels this week.',
    ),
  ],
  CyclePhase.ovulation: [
    PhaseCard(
      'Spiritual:Gratitude',
      'Spiritual',
      'Gratitude',
      'Who or what made today a little brighter?',
    ),
    PhaseCard(
      'Nourish:Keep hydrated',
      'Nourish',
      'Keep hydrated',
      'Water through the day, and balanced meals that keep you going.',
    ),
    PhaseCard(
      'Ritual:Move for joy',
      'Ritual',
      'Move for joy',
      'Dance, swim, cycle, or anything you simply enjoy.',
    ),
  ],
  CyclePhase.luteal: [
    PhaseCard(
      'Spiritual:Ground yourself',
      'Spiritual',
      'Ground yourself',
      'Feet on the floor, three slow breaths. What boundary would help this week?',
    ),
    PhaseCard(
      'Nourish:Steady energy',
      'Nourish',
      'Steady energy',
      'Complex carbohydrates such as oats, beans or potatoes, plus regular meals.',
    ),
    PhaseCard(
      'Ritual:Slow movement',
      'Ritual',
      'Slow movement',
      'Walking, yoga or Pilates, and a wind-down routine before bed.',
    ),
  ],
};
