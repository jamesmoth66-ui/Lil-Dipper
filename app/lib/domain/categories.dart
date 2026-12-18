/// What a user can log for a day. Keys are stored in the database, so they
/// must never change once released; labels can.
enum Category {
  flow('Flow', single: true),
  symptom('Symptoms'),
  mood('Mood'),
  discharge('Discharge', single: true),
  sex('Sex', single: true),
  ovulationTest('Ovulation test', single: true),
  feeling('How the day feels', single: true),
  // Basal body temperature. The value is degrees Celsius, two decimals,
  // e.g. '36.55'; shown in the user's chosen unit.
  temperature('Temperature', single: true),
  note('Note', single: true);

  const Category(this.label, {this.single = false});

  final String label;

  /// Only one option can be chosen per day.
  final bool single;

  static Category? byKey(String key) {
    for (final c in values) {
      if (c.name == key) return c;
    }
    return null;
  }
}

class CategoryOption {
  const CategoryOption(this.key, this.label);
  final String key;
  final String label;
}

const Map<Category, List<CategoryOption>> categoryOptions = {
  Category.flow: [
    CategoryOption('spotting', 'Spotting'),
    CategoryOption('light', 'Light'),
    CategoryOption('medium', 'Medium'),
    CategoryOption('heavy', 'Heavy'),
  ],
  Category.symptom: [
    CategoryOption('cramps', 'Cramps'),
    CategoryOption('headache', 'Headache'),
    CategoryOption('bloating', 'Bloating'),
    CategoryOption('tender_breasts', 'Tender breasts'),
    CategoryOption('acne', 'Acne'),
    CategoryOption('backache', 'Backache'),
    CategoryOption('fatigue', 'Fatigue'),
    CategoryOption('nausea', 'Nausea'),
    CategoryOption('cravings', 'Cravings'),
  ],
  Category.mood: [
    CategoryOption('calm', 'Relaxed'),
    CategoryOption('happy', 'Happy'),
    CategoryOption('energetic', 'Energetic'),
    CategoryOption('sad', 'Sad'),
    CategoryOption('anxious', 'Anxious'),
    CategoryOption('irritable', 'Irritable'),
    CategoryOption('mood_swings', 'Mood swings'),
  ],
  Category.discharge: [
    CategoryOption('none', 'None'),
    CategoryOption('sticky', 'Sticky'),
    CategoryOption('creamy', 'Creamy'),
    CategoryOption('watery', 'Watery'),
    CategoryOption('egg_white', 'Egg white'),
    CategoryOption('unusual', 'Unusual'),
  ],
  Category.sex: [
    CategoryOption('protected', 'Protected'),
    CategoryOption('unprotected', 'Unprotected'),
  ],
  // Shown as the willow's weather on Today. Keys match Atmosphere names.
  Category.feeling: [
    CategoryOption('still', 'Calm'),
    CategoryOption('mist', 'Low energy'),
    CategoryOption('breeze', 'Restless'),
    CategoryOption('sun', 'Bright'),
    CategoryOption('rain', 'Overwhelmed'),
  ],
  Category.ovulationTest: [
    CategoryOption('negative', 'Negative'),
    CategoryOption('positive', 'Positive'),
  ],
};

String optionLabel(Category c, String key, {bool fahrenheit = false}) => c == Category.temperature
    ? formatTemperature(double.tryParse(key), fahrenheit: fahrenheit)
    : categoryOptions[c]?.where((o) => o.key == key).firstOrNull?.label ?? key;

/// Plausible basal temperatures, in Celsius.
const minTemperatureC = 34.0, maxTemperatureC = 42.0;

double cToF(double c) => c * 9 / 5 + 32;
double fToC(double f) => (f - 32) * 5 / 9;

/// The stored form of a temperature: Celsius with two decimals.
String temperatureKey(double celsius) => celsius.toStringAsFixed(2);

String formatTemperature(double? celsius, {bool fahrenheit = false}) {
  if (celsius == null) return '–';
  return fahrenheit ? '${cToF(celsius).toStringAsFixed(1)} °F' : '${celsius.toStringAsFixed(2)} °C';
}

/// Flow levels that count as a period day (spotting does not).
const periodFlowKeys = {'light', 'medium', 'heavy'};
