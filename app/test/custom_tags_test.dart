import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/data/repositories.dart';
import 'package:lil_dipper/domain/categories.dart';

void main() {
  test('custom tags parse and tolerate bad data', () {
    expect(const AppSettings({}).customTags, isEmpty);
    expect(const AppSettings({'custom_tags': 'not json'}).customTags, isEmpty);
    expect(const AppSettings({'custom_tags': '{"id":"x"}'}).customTags, isEmpty);
    final s = AppSettings({'custom_tags': '[{"id":"t1","label":"Coffee"},{"id":2,"label":"bad"},"x"]'});
    expect(s.customTags.map((t) => (t.id, t.label)), [('t1', 'Coffee')]);
    expect(s.tagLabels, {'t1': 'Coffee'});
    expect(optionLabel(Category.tag, 't1', tags: s.tagLabels), 'Coffee');
    expect(optionLabel(Category.tag, 'deleted', tags: s.tagLabels), '');
  });
}
