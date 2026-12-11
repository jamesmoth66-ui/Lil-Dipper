// Renders willow design-preview images into docs/design/img.
// Run: flutter test tool/render_willow_test.dart   (not part of CI)
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/ui/willow/willow_painter.dart';

const cell = Size(412, 440);

Widget scene(WillowPainter p, [Size size = cell]) =>
    SizedBox.fromSize(size: size, child: CustomPaint(size: size, painter: p));

Widget grid(List<Widget> children, int cols, [Size size = cell]) {
  final rows = <Widget>[];
  for (var i = 0; i < children.length; i += cols) {
    rows.add(Row(mainAxisSize: MainAxisSize.min, children: [
      for (final c in children.sublist(i, (i + cols).clamp(0, children.length)))
        Padding(padding: const EdgeInsets.all(6), child: c),
    ]));
  }
  return Column(mainAxisSize: MainAxisSize.min, children: rows);
}

Future<void> render(WidgetTester tester, String name, Widget child, Size size) async {
  final key = GlobalKey();
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: key,
        child: ColoredBox(color: const Color(0xFFF4EFE6), child: child),
      ),
    ),
  ));
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('../docs/design/img/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

WillowPainter painter(double season,
        {double moon = 140, Atmosphere a = Atmosphere.still, List<LeafDrop> drops = const [], double time = 4}) =>
    WillowPainter(season: season, time: time, moonElongation: moon, atmosphere: a, drops: drops);

void main() {
  testWidgets('render willow previews', (tester) async {
    final names = ['menstrual', 'follicular', 'ovulation', 'luteal'];
    final moons = [30.0, 100.0, 180.0, 250.0];
    for (var i = 0; i < 4; i++) {
      await render(tester, 'willow-${names[i]}', scene(painter(i.toDouble(), moon: moons[i])),
          const Size(424, 452));
    }
    final wide = Size(4 * 424, 452);
    await render(tester, 'sheet-seasons',
        grid([for (var i = 0; i < 4; i++) scene(painter(i.toDouble(), moon: moons[i]))], 4), wide);
    await render(tester, 'sheet-transitions',
        grid([for (final s in [0.5, 1.5, 2.5, 3.5]) scene(painter(s))], 4), wide);
    await render(
        tester,
        'sheet-atmospheres',
        grid([
          for (final a in Atmosphere.values) scene(painter(1, moon: 100, a: a)),
          scene(painter(3, moon: 250, time: 5, drops: [LeafDrop(9, 3.0), LeafDrop(31, 0.9)])),
        ], 3),
        Size(3 * 424, 2 * 452));
    const small = Size(206, 220);
    await render(
        tester,
        'sheet-moons',
        grid([for (final e in [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0]) scene(painter(0, moon: e), small)],
            8, small),
        Size(8 * 218, 232));
  });
}
