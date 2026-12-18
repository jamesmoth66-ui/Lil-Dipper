import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'willow_palette.dart';

/// User-chosen atmosphere around the tree. Never inferred from data.
enum Atmosphere {
  still('Still water', 'Calm'),
  mist('Mist', 'Low energy'),
  breeze('Breeze', 'Restless'),
  sun('Warm sun', 'Bright'),
  rain('Rain', 'Overwhelmed');

  const Atmosphere(this.label, this.feeling);
  final String label;
  final String feeling;
}

/// A leaf the user's logging released, and when.
class LeafDrop {
  LeafDrop(this.strand, this.startedAt);
  final int strand;
  final double startedAt; // seconds on the scene clock
  static const fallSeconds = 3.2;
  static const rippleSeconds = 2.2;
  double get endsAt => startedAt + fallSeconds + rippleSeconds;
}

/// Draws the willow scene. Geometry is fixed (seeded), so every season is
/// the same tree; only colour, leaf density, light and particles change.
///
/// Leaves are batched as round-capped line segments in one draw call per
/// colour tier, which keeps a frame cheap even on older phones.
class WillowPainter extends CustomPainter {
  WillowPainter({
    required this.season,
    required this.time,
    required this.moonElongation,
    required this.atmosphere,
    required this.drops,
    this.moonRectOut,
  });

  /// Continuous seasonal position, 0 menstrual … 3 luteal.
  final double season;

  /// Scene clock in seconds. Constant when motion is reduced.
  final double time;

  /// Sun–Moon elongation in degrees (0 new, 180 full), from real astronomy.
  final double moonElongation;
  final Atmosphere atmosphere;
  final List<LeafDrop> drops;

  /// Receives the moon's on-screen rect so taps can open the moon sheet.
  final void Function(Rect)? moonRectOut;

  static const _strands = 72;
  static const _leavesPerStrand = 34;

  double _weight(int phase) {
    final d = ((season - phase) % 4 + 4) % 4;
    final dist = math.min(d, 4 - d);
    return (1 - dist).clamp(0.0, 1.0);
  }

  // Deterministic pseudo-random in [0,1) from integers.
  static double _rand(int a, [int b = 0]) {
    var h = a * 374761393 + b * 668265263;
    h = (h ^ (h >> 13)) * 1274126177;
    h ^= h >> 16;
    return (h & 0xFFFFFF) / 0x1000000;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final p = WillowPalette.at(season);
    final w = size.width, h = size.height;
    final waterY = h * 0.70;
    final wind =
        switch (atmosphere) {
          Atmosphere.still => 0.25,
          Atmosphere.breeze => 1.8,
          Atmosphere.rain => 1.1,
          _ => 0.7,
        } *
        (0.8 + 0.4 * _weight(1)) *
        (1 - 0.35 * _weight(3)); // autumn breeze is softer

    _sky(canvas, size, p, waterY);
    final moonRect = _moon(canvas, size, p, waterY);
    moonRectOut?.call(moonRect);
    if (atmosphere == Atmosphere.sun) _sunRays(canvas, size, p);
    _hills(canvas, size, p, waterY);

    // Water and reflection.
    final waterRect = Rect.fromLTRB(0, waterY, w, h);
    canvas.drawRect(
      waterRect,
      Paint()
        ..shader = ui.Gradient.linear(Offset(0, waterY), Offset(0, h), [
          p.water,
          p.waterDeep,
        ]),
    );
    canvas.save();
    canvas.clipRect(waterRect);
    canvas.translate(0, 2 * waterY);
    canvas.scale(1, -1);
    _hills(canvas, size, p, waterY, reflected: true);
    _tree(canvas, size, p, waterY, wind, reflected: true);
    canvas.restore();
    // The moon's reflection: placed where a viewer would see it on the
    // pond (compressed towards the shore), with shimmer across it.
    final reflectedMoon = Rect.fromCenter(
      center: Offset(
        moonRect.center.dx,
        waterY + (waterY - moonRect.center.dy) * 0.42,
      ),
      width: moonRect.width,
      height: moonRect.height * 0.92,
    );
    _moonDisc(canvas, reflectedMoon, p, reflected: true);
    final shimmer = Paint()
      ..color = p.waterDeep.withValues(alpha: 0.22)
      ..strokeWidth = 1.2;
    for (var i = 0; i < 5; i++) {
      final y = reflectedMoon.top + reflectedMoon.height * (0.15 + 0.18 * i);
      final dx = math.sin(time * 0.9 + i * 1.3) * 3;
      canvas.drawLine(
        Offset(reflectedMoon.left - 6 + dx, y),
        Offset(reflectedMoon.right + 6 + dx, y),
        shimmer,
      );
    }
    _waterShimmer(canvas, size, p, waterY);

    _tree(canvas, size, p, waterY, wind);
    _ambientLeaves(canvas, size, p, waterY);
    _drops(canvas, size, p, waterY, wind);
    if (_weight(2) > 0) _fireflies(canvas, size, p, waterY, _weight(2));
    if (atmosphere == Atmosphere.mist) _mist(canvas, size, p, waterY);
    if (atmosphere == Atmosphere.rain) _rain(canvas, size, p, waterY);
  }

  void _sky(Canvas canvas, Size size, WillowPalette p, double waterY) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, waterY),
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, waterY), [
          p.skyTop,
          p.skyHorizon,
        ]),
    );
    // A few stars at night.
    if (p.night > 0.5) {
      final star = Paint()
        ..color = p.light.withValues(alpha: (p.night - 0.5) * 1.2);
      for (var i = 0; i < 28; i++) {
        final twinkle = 0.6 + 0.4 * math.sin(time * (0.6 + _rand(i, 9)) + i);
        canvas.drawCircle(
          Offset(_rand(i, 1) * size.width, _rand(i, 2) * waterY * 0.55),
          0.6 + _rand(i, 3) * 0.9 * twinkle,
          star,
        );
      }
    }
  }

  Rect _moon(Canvas canvas, Size size, WillowPalette p, double waterY) {
    final r = size.shortestSide * 0.055;
    final c = Offset(size.width * 0.80, waterY * 0.22);
    final rect = Rect.fromCircle(center: c, radius: r);
    // Soft halo, stronger at night.
    canvas.drawCircle(
      c,
      r * 2.6,
      Paint()
        ..shader = ui.Gradient.radial(c, r * 2.6, [
          p.light.withValues(alpha: 0.10 + 0.22 * p.night),
          p.light.withValues(alpha: 0),
        ]),
    );
    _moonDisc(canvas, rect, p);
    return rect;
  }

  /// The lit shape follows the real elongation (northern-hemisphere view:
  /// waxing lit on the right).
  void _moonDisc(
    Canvas canvas,
    Rect rect,
    WillowPalette p, {
    bool reflected = false,
  }) {
    final c = rect.center;
    final r = rect.width / 2;
    final alpha = reflected ? 0.45 : 1.0;
    final visibility = 0.55 + 0.45 * p.night;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = Color.lerp(
          p.skyTop,
          p.light,
          0.12,
        )!.withValues(alpha: 0.55 * alpha * p.night),
    );
    final e = moonElongation % 360;
    final waxing = e < 180;
    final k = math.cos(e * math.pi / 180); // 1 new, -1 full
    final lit = Path();
    // Outer limb: a half circle on the lit side.
    lit.addArc(rect, waxing ? -math.pi / 2 : math.pi / 2, math.pi);
    // Terminator: half ellipse back to the start.
    final tx = r * k.abs();
    final ell = Rect.fromCenter(center: c, width: 2 * tx, height: 2 * r);
    // Crescent: the terminator bulges towards the lit limb; gibbous: away.
    // After the limb arc we are at the bottom (waxing) or top (waning);
    // sweeping -π returns via the lit side, +π via the dark side.
    final crescent = k > 0; // less than half lit
    final startAngle = waxing ? math.pi / 2 : -math.pi / 2;
    final sweep = crescent ? -math.pi : math.pi;
    lit.arcTo(ell, startAngle, sweep, false);
    lit.close();
    canvas.drawPath(
      lit,
      Paint()..color = p.light.withValues(alpha: visibility * alpha),
    );
  }

  void _sunRays(Canvas canvas, Size size, WillowPalette p) {
    final origin = Offset(size.width * 0.12, -size.height * 0.05);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(origin, size.longestSide * 0.9, [
          const Color(0xFFFFD98A).withValues(alpha: 0.30),
          const Color(0xFFFFD98A).withValues(alpha: 0),
        ]),
    );
    for (var i = 0; i < 5; i++) {
      final a = 0.55 + i * 0.13 + 0.02 * math.sin(time * 0.3 + i);
      final path = Path()
        ..moveTo(origin.dx, origin.dy)
        ..lineTo(
          origin.dx + math.cos(a - 0.03) * size.height * 1.4,
          origin.dy + math.sin(a - 0.03) * size.height * 1.4,
        )
        ..lineTo(
          origin.dx + math.cos(a + 0.03) * size.height * 1.4,
          origin.dy + math.sin(a + 0.03) * size.height * 1.4,
        )
        ..close();
      canvas.drawPath(
        path,
        Paint()..color = const Color(0xFFFFF1C9).withValues(alpha: 0.13),
      );
    }
  }

  void _hills(
    Canvas canvas,
    Size size,
    WillowPalette p,
    double waterY, {
    bool reflected = false,
  }) {
    void layer(Color color, double height, int seed) {
      final path = Path()..moveTo(0, waterY);
      for (var x = 0.0; x <= size.width; x += size.width / 40) {
        final u = x / size.width;
        final y =
            waterY -
            height *
                (0.55 +
                    0.25 * math.sin(u * 5.1 + seed) +
                    0.20 * math.sin(u * 11.3 + seed * 2.0));
        path.lineTo(x, y);
      }
      path
        ..lineTo(size.width, waterY)
        ..close();
      canvas.drawPath(
        path,
        Paint()..color = reflected ? Color.lerp(color, p.water, 0.5)! : color,
      );
    }

    layer(p.hillsFar, size.height * 0.10, 1);
    layer(p.hillsNear, size.height * 0.055, 4);
  }

  // Tree layout constants (fractions of width/height).
  static const _cx = 0.44, _crownTop = 0.11;

  /// Anchor of strand [s] on one of three canopy layers (0 back … 2 front).
  Offset _anchor(int s, double w, double h) => _anchorAt(s, w, h);

  static Offset _anchorAt(int s, double w, double h) {
    final layer = s % 3;
    final u = _rand(s, 11);
    final wf = const [0.95, 0.80, 0.60][layer];
    final x = w * _cx + (u - 0.5) * 2 * 0.41 * w * wf;
    final y =
        h * (_crownTop + const [0.0, 0.035, 0.08][layer]) +
        math.pow((2 * u - 1).abs(), 2.2) * h * 0.17 * (1.15 - wf * 0.3);
    return Offset(x, y);
  }

  /// Fixed geometry: trunk, limbs, canopy volume, hanging strands.
  void _tree(
    Canvas canvas,
    Size size,
    WillowPalette p,
    double waterY,
    double wind, {
    bool reflected = false,
  }) {
    final w = size.width, h = size.height;
    final cx = w * _cx;
    Color tone(Color c) => reflected ? Color.lerp(c, p.water, 0.55)! : c;
    Color depth(Color c, int layer) =>
        Color.lerp(c, p.skyHorizon, const [0.32, 0.12, 0.0][layer])!;

    // Grassy bank the tree stands on.
    final bank = Path()
      ..moveTo(cx - w * 0.30, waterY)
      ..quadraticBezierTo(
        cx - w * 0.05,
        waterY - h * 0.045,
        cx + w * 0.26,
        waterY,
      )
      ..close();
    canvas.drawPath(
      bank,
      Paint()..color = tone(Color.lerp(p.hillsNear, p.trunk, 0.35)!),
    );

    // Soft canopy volume behind the strands.
    for (var i = 0; i < 5; i++) {
      final c = Offset(
        cx + (i - 2) * w * 0.13,
        h * (_crownTop + 0.09 + 0.03 * (i % 2)),
      );
      final r = w * 0.17;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = ui.Gradient.radial(c, r, [
            tone(depth(p.foliage, 0)).withValues(alpha: 0.16 * p.density),
            tone(depth(p.foliage, 0)).withValues(alpha: 0),
          ]),
      );
    }

    // Trunk: S-curved, flared at the base, forking into two leaders.
    final baseY = waterY - h * 0.02;
    final forkY = h * 0.36;
    final trunk = Path()
      ..moveTo(cx - w * 0.050, baseY)
      ..cubicTo(
        cx - w * 0.012,
        baseY - h * 0.06,
        cx - w * 0.040,
        forkY + h * 0.12,
        cx - w * 0.020,
        forkY,
      )
      ..lineTo(cx + w * 0.018, forkY)
      ..cubicTo(
        cx + w * 0.004,
        forkY + h * 0.12,
        cx + w * 0.034,
        baseY - h * 0.07,
        cx + w * 0.058,
        baseY,
      )
      ..quadraticBezierTo(cx, baseY + h * 0.012, cx - w * 0.050, baseY)
      ..close();
    final trunkPaint = Paint()..color = tone(p.trunk);
    canvas.drawPath(trunk, trunkPaint);

    // Limbs from the fork to the canopy, tapering.
    final limb = Paint()
      ..color = tone(p.trunk)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final fork = Offset(cx, forkY);
    for (var i = 0; i < 11; i++) {
      final s = i * 4 + 1; // front/mid strands
      final end = _anchor(s, w, h);
      final out = (end.dx - fork.dx);
      limb.strokeWidth =
          w * (0.011 - 0.006 * (out.abs() / (w * 0.4)).clamp(0.0, 1.0));
      canvas.drawPath(
        Path()
          ..moveTo(fork.dx + out * 0.02, fork.dy)
          ..cubicTo(
            fork.dx + out * 0.20,
            fork.dy - h * 0.06,
            end.dx - out * 0.30,
            end.dy - h * 0.025,
            end.dx,
            end.dy + h * 0.01,
          ),
        limb,
      );
    }

    // Hanging strands and leaves, back layer first. Everything that
    // doesn't move comes from [_TreeGeometry], built once per size.
    final g = _TreeGeometry.of(size, waterY);
    final strandPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, w * 0.0014);
    final leafPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.2, w * 0.0048);
    final step = reflected ? 2 : 1;
    final density = p.density;
    final ends = [0, 0, 0];
    for (var layer = 0; layer < 3; layer++) {
      ends.fillRange(0, 3, 0);
      strandPaint.color = tone(depth(p.trunk, layer)).withValues(alpha: 0.45);
      final strands = Path();
      for (var s = layer; s < _strands; s += 3 * step) {
        final st = g.strands[s];
        final ax = st.anchor.dx, ay = st.anchor.dy;
        final sway =
            (math.sin(time * st.speed + st.phase) * 0.018 + 0.008) *
            wind *
            w *
            (0.6 + 0.2 * layer);
        strands.moveTo(ax, ay);
        for (var k = 1; k <= 10; k++) {
          final t = k / 10;
          strands.lineTo(ax + st.outward * t + sway * t * t, ay + st.length * t);
        }

        // Each leaf's angle turns with the sway: rotate its fixed direction.
        final turn = sway * 0.003;
        final ct = math.cos(turn), stn = math.sin(turn);
        final leaves = st.leaves;
        for (var i = 0; i < leaves.length; i += _TreeGeometry.stride) {
          if (leaves[i] > density) continue;
          final t = leaves[i + 1];
          final c = leaves[i + 2], sn = leaves[i + 3], len = leaves[i + 4];
          final tier = leaves[i + 5].toInt();
          final qx = ax + st.outward * t + sway * t * t;
          final qy = ay + st.length * t;
          final buf = g.buffers[tier];
          var n = ends[tier];
          buf[n++] = qx;
          buf[n++] = qy;
          buf[n++] = qx + (c * ct - sn * stn) * len;
          buf[n++] = qy + (sn * ct + c * stn) * len;
          ends[tier] = n;
        }
      }
      canvas.drawPath(strands, strandPaint);
      final colours = [
        p.foliage,
        Color.lerp(p.foliage, p.foliageLight, 0.5)!,
        // Autumn mixes in a dusty-rose accent; other seasons a highlight.
        Color.lerp(p.foliageLight, p.accent, 0.55 * _weight(3))!,
      ];
      for (var i = 0; i < 3; i++) {
        if (ends[i] == 0) continue;
        leafPaint.color = tone(depth(colours[i], layer))
            .withValues(alpha: reflected ? 0.42 : 0.88);
        canvas.drawRawPoints(
          ui.PointMode.lines,
          Float32List.sublistView(g.buffers[i], 0, ends[i]),
          leafPaint,
        );
      }
    }

    // A few grass blades on the bank.
    if (!reflected) {
      final grass = Paint()
        ..color = tone(Color.lerp(p.hillsNear, p.foliage, 0.4)!)
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 26; i++) {
        final x = cx - w * 0.26 + w * 0.50 * _rand(i, 90);
        final rel = ((x - cx) / (w * 0.28)).clamp(-1.0, 1.0);
        final y = waterY - h * 0.04 * (1 - rel * rel) + 1;
        final bend = math.sin(time * 0.8 + i) * wind * 1.5;
        canvas.drawLine(
          Offset(x, y),
          Offset(x + bend + (_rand(i, 91) - 0.5) * 4, y - 5 - 6 * _rand(i, 92)),
          grass,
        );
      }
    }
  }

  void _waterShimmer(Canvas canvas, Size size, WillowPalette p, double waterY) {
    final line = Paint()
      ..color = p.light.withValues(
        alpha: atmosphere == Atmosphere.still ? 0.10 : 0.16,
      )
      ..strokeWidth = 1;
    for (var i = 0; i < 14; i++) {
      final y = waterY + (size.height - waterY) * (0.08 + 0.9 * _rand(i, 50));
      final drift = math.sin(time * 0.4 + i) * size.width * 0.02;
      final x = _rand(i, 51) * size.width + drift;
      final len = size.width * (0.05 + 0.10 * _rand(i, 52));
      canvas.drawLine(Offset(x, y), Offset(x + len, y), line);
    }
  }

  /// A few ambient falling leaves in winter and autumn.
  void _ambientLeaves(
    Canvas canvas,
    Size size,
    WillowPalette p,
    double waterY,
  ) {
    final amount = math.max(_weight(0), _weight(3));
    if (amount <= 0) return;
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.6, size.width * 0.007);
    for (var i = 0; i < 4; i++) {
      final period = 9.0 + 3 * _rand(i, 60);
      final t = ((time + _rand(i, 61) * period) % period) / period;
      final start = Offset(
        size.width * (0.18 + 0.5 * _rand(i, 62)),
        size.height * 0.25,
      );
      final y = start.dy + (waterY - start.dy) * t;
      final x =
          start.dx +
          math.sin(t * 6 + i) * size.width * 0.03 +
          t * size.width * 0.05;
      final a = math.sin(t * 9 + i) * 0.8;
      paint.color = p.foliageLight.withValues(
        alpha: amount * 0.8 * (1 - t * 0.3),
      );
      canvas.drawLine(
        Offset(x, y),
        Offset(x + math.cos(a) * 6, y + math.sin(a) * 6),
        paint,
      );
    }
  }

  /// Leaves released by logging: fall, touch the water, ripple out.
  void _drops(
    Canvas canvas,
    Size size,
    WillowPalette p,
    double waterY,
    double wind,
  ) {
    for (final d in drops) {
      final age = time - d.startedAt;
      if (age < 0) continue;
      final anchor = _anchor(d.strand, size.width, size.height);
      final startY = anchor.dy + (waterY - anchor.dy) * 0.6;
      final landX = anchor.dx + size.width * 0.05;
      if (age < LeafDrop.fallSeconds) {
        final t = age / LeafDrop.fallSeconds;
        final eased = t * t * (3 - 2 * t);
        final y = startY + (waterY - startY) * eased;
        final x =
            anchor.dx +
            (landX - anchor.dx) * t +
            math.sin(t * 7) * size.width * 0.025;
        final a = math.sin(t * 10) * 0.9;
        canvas.drawLine(
          Offset(x, y),
          Offset(x + math.cos(a) * 7, y + math.sin(a) * 7),
          Paint()
            ..color = p.foliageLight
            ..strokeWidth = math.max(2, size.width * 0.008)
            ..strokeCap = StrokeCap.round,
        );
      } else {
        final t = (age - LeafDrop.fallSeconds) / LeafDrop.rippleSeconds;
        if (t > 1) continue;
        for (var ring = 0; ring < 2; ring++) {
          final rt = (t - ring * 0.25).clamp(0.0, 1.0);
          if (rt <= 0) continue;
          final rx = size.width * 0.09 * rt;
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(landX, waterY + 6),
              width: 2 * rx,
              height: rx * 0.45,
            ),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2
              ..color = p.light.withValues(alpha: 0.5 * (1 - rt)),
          );
        }
      }
    }
  }

  void _fireflies(
    Canvas canvas,
    Size size,
    WillowPalette p,
    double waterY,
    double amount,
  ) {
    for (var i = 0; i < 16; i++) {
      final x =
          size.width * (0.1 + 0.8 * _rand(i, 70)) +
          math.sin(time * 0.35 + i) * 14;
      final y =
          waterY * (0.45 + 0.5 * _rand(i, 71)) +
          math.cos(time * 0.27 + i * 2) * 10;
      final glow =
          (0.5 + 0.5 * math.sin(time * (0.9 + _rand(i, 72)) + i * 1.7)) *
          amount;
      final c = Offset(x, y);
      canvas.drawCircle(
        c,
        6,
        Paint()
          ..shader = ui.Gradient.radial(c, 6, [
            p.accent.withValues(alpha: 0.55 * glow),
            p.accent.withValues(alpha: 0),
          ]),
      );
      canvas.drawCircle(
        c,
        1.3,
        Paint()..color = p.accent.withValues(alpha: glow),
      );
    }
  }

  void _mist(Canvas canvas, Size size, WillowPalette p, double waterY) {
    for (var i = 0; i < 3; i++) {
      final y = waterY - size.height * (0.04 + 0.08 * i);
      final dx = math.sin(time * 0.08 + i) * size.width * 0.06;
      final rect = Rect.fromCenter(
        center: Offset(size.width / 2 + dx, y),
        width: size.width * 1.6,
        height: size.height * 0.16,
      );
      canvas.drawOval(
        rect,
        Paint()
          ..shader = ui.Gradient.radial(rect.center, rect.width / 2, [
            p.light.withValues(alpha: 0.30),
            p.light.withValues(alpha: 0),
          ]),
      );
    }
  }

  void _rain(Canvas canvas, Size size, WillowPalette p, double waterY) {
    // A cool, overcast wash, then streaks that contrast with the sky.
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF4A5868).withValues(alpha: 0.22),
    );
    final streak = p.night > 0.5
        ? p.light
        : Color.lerp(p.waterDeep, const Color(0xFF3C4A58), 0.5)!;
    final paint = Paint()
      ..color = streak.withValues(alpha: 0.45)
      ..strokeWidth = 1.1;
    for (var i = 0; i < 60; i++) {
      final speed = 0.9 + 0.3 * _rand(i, 80);
      final t = ((time * speed + _rand(i, 81)) % 1.0);
      final x = _rand(i, 82) * size.width + t * 14;
      final y = t * size.height;
      canvas.drawLine(Offset(x, y), Offset(x + 3, y + 11), paint);
      if (y > waterY && y < waterY + 8) {
        canvas.drawOval(
          Rect.fromCenter(center: Offset(x, y + 2), width: 10, height: 3),
          Paint()
            ..style = PaintingStyle.stroke
            ..color = p.light.withValues(alpha: 0.25),
        );
      }
    }
  }

  @override
  bool shouldRepaint(WillowPainter old) =>
      old.time != time ||
      old.season != season ||
      old.moonElongation != moonElongation ||
      old.atmosphere != atmosphere ||
      old.drops.length != drops.length;
}

/// The parts of the tree that never move for a given size: strand anchors,
/// lengths and sway timing, and every leaf's place, direction and length.
/// Hashing them every frame was most of the painter's work.
class _TreeGeometry {
  _TreeGeometry._(this.size, this.strands)
      : buffers = List.generate(
          3,
          (_) => Float32List(WillowPainter._strands * WillowPainter._leavesPerStrand * 4),
        );

  final Size size;
  final List<_Strand> strands;

  /// Reused each frame for the three leaf colour tiers.
  final List<Float32List> buffers;

  /// Per leaf: density key, position along the strand, cos and sin of its
  /// direction, length, colour tier.
  static const stride = 6;

  static _TreeGeometry? _last;

  static _TreeGeometry of(Size size, double waterY) {
    final last = _last;
    if (last != null && last.size == size) return last;
    return _last = _build(size, waterY);
  }

  static _TreeGeometry _build(Size size, double waterY) {
    final w = size.width, h = size.height;
    final cx = w * WillowPainter._cx;
    double rand(int a, int b) => WillowPainter._rand(a, b);
    final leafLen = w * 0.021;
    const per = WillowPainter._leavesPerStrand;
    return _TreeGeometry._(size, [
      for (var s = 0; s < WillowPainter._strands; s++)
        () {
          final layer = s % 3;
          final anchor = WillowPainter._anchorAt(s, w, h);
          final reach = waterY - h * 0.015 - anchor.dy;
          final leaves = Float64List(per * stride);
          for (var j = 0; j < per; j++) {
            final t = 0.04 + 0.96 * j / per;
            final side = j.isEven ? 1.0 : -1.0;
            final angle = math.pi / 2 + side * (0.22 + 0.25 * rand(s, 200 + j));
            final o = j * stride;
            leaves[o] = rand(s, 100 + j);
            leaves[o + 1] = t;
            leaves[o + 2] = math.cos(angle);
            leaves[o + 3] = math.sin(angle);
            leaves[o + 4] = leafLen * (0.6 + 0.6 * rand(s, 300 + j)) * (1 - 0.45 * t);
            leaves[o + 5] = (rand(s, 400 + j) * 3).floor().clamp(0, 2).toDouble();
          }
          return _Strand(
            anchor: anchor,
            length: reach * (layer == 2 ? 0.80 + 0.2 * rand(s, 12) : 0.55 + 0.35 * rand(s, 12)),
            outward: (anchor.dx - cx) * 0.10,
            phase: rand(s, 13) * math.pi * 2,
            speed: 0.5 + 0.25 * rand(s, 14),
            leaves: leaves,
          );
        }(),
    ]);
  }
}

class _Strand {
  const _Strand({
    required this.anchor,
    required this.length,
    required this.outward,
    required this.phase,
    required this.speed,
    required this.leaves,
  });
  final Offset anchor;
  final double length;
  final double outward;
  final double phase;
  final double speed;
  final Float64List leaves;
}
