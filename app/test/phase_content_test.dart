import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/ui/design/phase_content.dart';

void main() {
  test('phase card ids are unique and keep the ids already stored', () {
    final cards = phaseCards.values.expand((c) => c).toList();
    expect(cards.map((c) => c.id).toSet(), hasLength(cards.length));
    // Saved "Useful" / "Not for me" choices use these; never change one.
    expect(cards.first.id, 'Spiritual:Let something go');
    expect(cards.every((c) => c.id.contains(':') && !c.id.startsWith('insight:')), isTrue);
  });
}
