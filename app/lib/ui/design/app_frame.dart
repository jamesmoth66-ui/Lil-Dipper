import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Watches the app's navigator for the dialog or sheet on top, so the
/// margins around the centred column can dim along with its own scrim.
class ModalWatch extends NavigatorObserver {
  /// The topmost open popup route (dialog, bottom sheet, picker), if any.
  final top = ValueNotifier<PopupRoute<dynamic>?>(null);
  final _open = <PopupRoute<dynamic>>[];

  void _sync() => top.value = _open.lastOrNull;

  void _add(Route<dynamic>? route) {
    if (route is! PopupRoute) return;
    _open.add(route);
    _sync();
  }

  /// A closing route stays until its fade-out has finished, so the margins
  /// fade out with the scrim instead of vanishing first.
  void _closing(Route<dynamic>? route) {
    if (route is! PopupRoute || !_open.contains(route)) return;
    final animation = route.animation;
    if (animation == null || animation.isDismissed) {
      _open.remove(route);
      _sync();
      return;
    }
    void done(AnimationStatus s) {
      if (s != AnimationStatus.dismissed) return;
      animation.removeStatusListener(done);
      _open.remove(route);
      _sync();
    }

    animation.addStatusListener(done);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _closing(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_open.remove(route)) _sync();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (_open.remove(oldRoute)) _sync();
    _add(newRoute);
  }
}

/// On wide screens (desktop web, tablets) keeps the app a phone-shaped
/// column in the middle. Dialogs and sheets dim only that column by
/// themselves, so the margins get the same scrim, and tapping them closes a
/// dialog that a tap outside would close anyway.
class AppFrame extends StatelessWidget {
  const AppFrame({super.key, required this.watch, required this.child, this.maxWidth = 600});

  final ModalWatch watch;
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: LayoutBuilder(
        builder: (context, box) {
          final side = math.max(0.0, (box.maxWidth - maxWidth) / 2);
          return Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
              ),
              if (side > 0)
                ValueListenableBuilder(
                  valueListenable: watch.top,
                  builder: (context, route, _) {
                    final color = route?.barrierColor;
                    final animation = route?.animation;
                    if (route == null || color == null || color.a == 0 || animation == null) {
                      return const SizedBox.shrink();
                    }
                    Widget margin() => ExcludeSemantics(
                          child: GestureDetector(
                            key: const ValueKey('frame-scrim'),
                            behavior: HitTestBehavior.opaque,
                            onTap: route.barrierDismissible ? () => route.navigator?.maybePop() : null,
                            child: FadeTransition(opacity: animation, child: ColoredBox(color: color)),
                          ),
                        );
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(width: side, child: margin()),
                        const Expanded(child: SizedBox.shrink()),
                        SizedBox(width: side, child: margin()),
                      ],
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}
