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

  test('custom tags from sync are held to the editor limits', () {
    final many = [for (var i = 0; i < 60; i++) '{"id":"t$i","label":"Tag $i"}'].join(',');
    expect(AppSettings({'custom_tags': '[$many]'}).customTags, hasLength(CustomTag.maxCount));
    final odd = AppSettings({
      'custom_tags': '[{"id":"a","label":"  ${'x' * 100}  "},{"id":"a","label":"Again"},'
          '{"id":"b","label":"   "},{"id":"","label":"No id"},{"id":"c","label":" Tea "}]',
    });
    expect(odd.customTags.map((t) => (t.id, t.label)), [('a', 'x' * CustomTag.maxLength), ('c', 'Tea')]);
  });
}
