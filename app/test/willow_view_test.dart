import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/ui/willow/willow_painter.dart';
import 'package:lil_dipper/ui/willow/willow_view.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the willow pauses while scrolled out of view and resumes on return', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(MaterialApp(
      home: CustomScrollView(controller: scroll, slivers: const [
        SliverToBoxAdapter(child: SizedBox(height: 300, child: WillowView(season: 1, moonElongation: 90))),
        SliverToBoxAdapter(child: SizedBox(height: 3000)),
      ]),
    ));
    double sceneTime() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint, skipOffstage: false))
        .map((c) => c.painter)
        .whereType<WillowPainter>()
        .single
        .time;
    Future<void> run(int ms) async {
      for (var i = 0; i < ms ~/ 16; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await run(300);
    final t0 = sceneTime();
    await run(300);
    expect(sceneTime(), greaterThan(t0), reason: 'animates while in view');

    scroll.jumpTo(320);
    await run(100);
    final t1 = sceneTime();
    await run(500);
    expect(sceneTime(), t1, reason: 'no frames while scrolled away');

    scroll.jumpTo(0);
    await run(300);
    expect(sceneTime(), greaterThan(t1), reason: 'resumes on return');

    // A partly visible scene keeps moving.
    scroll.jumpTo(200);
    final t2 = sceneTime();
    await run(300);
    expect(sceneTime(), greaterThan(t2));
    await tester.pumpWidget(const SizedBox());
  });
}
