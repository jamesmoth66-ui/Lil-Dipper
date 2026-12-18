import 'package:material_ui/material_ui.dart';

import '../../domain/categories.dart';

/// Icons that sit beside option labels in the log sheet. Labels always show
/// too: the icon is a quick visual anchor, never the only signal.
IconData? optionIcon(Category c, String key) => switch ((c, key)) {
      (Category.flow, 'spotting') => Icons.grain,
      (Category.flow, _) => Icons.water_drop_outlined,
      (Category.symptom, 'cramps') => Icons.bolt,
      (Category.symptom, 'headache') => Icons.psychology_alt_outlined,
      (Category.symptom, 'bloating') => Icons.bubble_chart_outlined,
      (Category.symptom, 'tender_breasts') => Icons.favorite_border,
      (Category.symptom, 'acne') => Icons.face_retouching_natural,
      (Category.symptom, 'backache') => Icons.accessibility_new,
      (Category.symptom, 'fatigue') => Icons.battery_2_bar,
      (Category.symptom, 'nausea') => Icons.sick_outlined,
      (Category.symptom, 'cravings') => Icons.cookie_outlined,
      (Category.mood, 'calm') => Icons.spa_outlined,
      (Category.mood, 'happy') => Icons.sentiment_satisfied_alt,
      (Category.mood, 'energetic') => Icons.directions_run,
      (Category.mood, 'sad') => Icons.sentiment_dissatisfied,
      (Category.mood, 'anxious') => Icons.blur_on,
      (Category.mood, 'irritable') => Icons.local_fire_department_outlined,
      (Category.mood, 'mood_swings') => Icons.swap_vert,
      (Category.feeling, 'still') => Icons.landscape_outlined,
      (Category.feeling, 'mist') => Icons.cloud_outlined,
      (Category.feeling, 'breeze') => Icons.air,
      (Category.feeling, 'sun') => Icons.wb_sunny_outlined,
      (Category.feeling, 'rain') => Icons.umbrella_outlined,
      (Category.ovulationTest, 'positive') => Icons.add_circle_outline,
      (Category.ovulationTest, 'negative') => Icons.remove_circle_outline,
      (Category.sex, 'protected') => Icons.shield_outlined,
      (Category.sex, 'unprotected') => Icons.favorite_border,
      (Category.pill, 'taken') => Icons.check_circle_outline,
      _ => null,
    };

/// Section icons for the log sheet headers.
IconData categoryIcon(Category c) => switch (c) {
      Category.flow => Icons.water_drop_outlined,
      Category.symptom => Icons.healing_outlined,
      Category.mood => Icons.mood,
      Category.discharge => Icons.opacity,
      Category.sex => Icons.favorite_border,
      Category.ovulationTest => Icons.science_outlined,
      Category.feeling => Icons.park_outlined,
      Category.temperature => Icons.thermostat,
      Category.tag => Icons.sell_outlined,
      Category.pill => Icons.medication_outlined,
      Category.note => Icons.edit_note,
    };

/// Number of drops drawn for a flow level, so levels differ by shape and
/// count as well as by word.
int flowDrops(String key) => switch (key) {
      'light' => 1,
      'medium' => 2,
      'heavy' => 3,
      _ => 0,
    };
