// Renders the app icon (an electric-blue crescent moon with three small
// stars on navy) into web/.
// The same shapes, in a 108x108 viewport, are in
// android/app/src/main/res/drawable/ic_launcher_foreground.xml.
// Run: flutter test tool/render_icon_test.dart   (not part of CI)
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

const background = Color(0xFF0B1A3A); // navy
const moon = Color(0xFF3D8BFF); // electric blue
const white = Color(0xFFFFFFFF);

/// Crescent: the part of circle (48,56) r22 outside circle (57,49) r19.
Path crescent() => Path()
  ..moveTo(45.09, 34.19)
  ..arcToPoint(const Offset(68.42, 64.18),
      radius: const Radius.circular(22), largeArc: true, clockwise: false)
  ..arcToPoint(const Offset(45.09, 34.19),
      radius: const Radius.circular(19), largeArc: false, clockwise: true)
  ..close();

const stars = [(Offset(74, 31), 3.0, 0.95), (Offset(82, 42), 2.3, 0.8), (Offset(80, 54), 1.8, 0.65)];

/// Draws the icon on a [size] square. [scale] enlarges the 108-unit artwork
/// around its centre: 1.0 keeps it inside the maskable safe zone.
Future<List<int>> render(int size, double scale) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final s = size / 108;
  canvas.drawRect(Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()), Paint()..color = background);
  canvas
    ..translate(size / 2, size / 2)
    ..scale(s * scale)
    ..translate(-54, -54);
  final paint = Paint()
    ..color = moon
    ..isAntiAlias = true;
  canvas.drawPath(crescent(), paint);
  for (final (c, r, a) in stars) {
    canvas.drawCircle(c, r, Paint()..color = white.withValues(alpha: a));
  }
  final image = await recorder.endRecording().toImage(size, size);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

void main() {
  test('render app icons', () async {
    const big = 1.45; // home-screen icons: fill more of the square
    final out = {
      'web/icons/Icon-180.png': await render(180, big),
      'web/icons/Icon-192.png': await render(192, big),
      'web/icons/Icon-512.png': await render(512, big),
      'web/icons/Icon-maskable-192.png': await render(192, 1.15),
      'web/icons/Icon-maskable-512.png': await render(512, 1.15),
      'web/favicon.png': await render(32, 1.6),
    };
    out.forEach((path, bytes) => File(path).writeAsBytesSync(bytes));
  });
}
