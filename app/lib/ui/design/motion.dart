import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Shared interaction feel: every tap gets visible feedback (a gentle press
/// scale) and, where the platform has it, a light haptic. iPhone web has no
/// haptics, so the visual feedback must stand on its own. Everything here is
/// switched off when the system asks for reduced motion.

bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

abstract final class LdMotion {
  static const fast = Duration(milliseconds: 120);
  static const medium = Duration(milliseconds: 240);
  static const slow = Duration(milliseconds: 420);
  static const curve = Curves.easeOutCubic;

  /// Duration, or zero when reduced motion is on.
  static Duration of(BuildContext context, Duration d) => reduceMotion(context) ? Duration.zero : d;
}

abstract final class LdHaptics {
  /// A selection changed (chips, toggles, calendar days).
  static void select() => HapticFeedback.selectionClick();

  /// Something was saved (a log, a period day).
  static void confirm() => HapticFeedback.lightImpact();
}

/// Scales its child down slightly while a pointer is pressed on it. It does
/// not handle taps itself, so it can wrap any InkWell, button or chip.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.scale = 0.96});
  final Widget child;
  final double scale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return widget.child;
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: LdMotion.fast,
        curve: LdMotion.curve,
        child: widget.child,
      ),
    );
  }
}

/// Text that rolls to its new value (cycle day numbers, averages).
class AnimatedValueText extends StatelessWidget {
  const AnimatedValueText(this.value, {super.key, this.style, this.textAlign});
  final String value;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: LdMotion.of(context, LdMotion.medium),
        switchInCurve: LdMotion.curve,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(anim),
            child: child,
          ),
        ),
        layoutBuilder: (current, previous) => Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [...previous, ?current],
        ),
        child: Text(value, key: ValueKey(value), style: style, textAlign: textAlign),
      );
}

/// Fades and gently lifts content in the first time it is built (cards,
/// panels). No-op with reduced motion.
class FadeIn extends StatelessWidget {
  const FadeIn({super.key, required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return child;
    final total = LdMotion.slow + delay;
    final start = delay.inMicroseconds / total.inMicroseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: LdMotion.curve),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * 12), child: child),
      ),
      child: child,
    );
  }
}

/// AnimatedSize that steps straight to the new size under reduced motion
/// (AnimatedSize asserts when given a zero duration).
class LdAnimatedSize extends StatelessWidget {
  const LdAnimatedSize({super.key, required this.child, this.alignment = Alignment.topLeft});
  final Widget child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => reduceMotion(context)
      ? child
      : AnimatedSize(
          duration: LdMotion.medium,
          curve: LdMotion.curve,
          alignment: alignment,
          child: child,
        );
}
