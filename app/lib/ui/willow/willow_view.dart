import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'willow_painter.dart';

/// Lets callers release a leaf (e.g. after logging) without rebuilding.
class WillowController extends ChangeNotifier {
  void dropLeaf() => notifyListeners();
}

/// The animated willow scene. Animates at about 30 fps while visible and
/// stops entirely when the platform asks for reduced motion; then a single
/// still frame is drawn and logging confirmation is a static ripple.
///
/// It also pauses while scrolled out of sight. That check assumes the scene
/// sits at the top of its scroll view, as it does on Today.
class WillowView extends StatefulWidget {
  const WillowView({
    super.key,
    required this.season,
    required this.moonElongation,
    this.atmosphere = Atmosphere.still,
    this.controller,
    this.onMoonTap,
    this.semanticLabel,
  });

  final double season;
  final double moonElongation;
  final Atmosphere atmosphere;
  final WillowController? controller;
  final VoidCallback? onMoonTap;
  final String? semanticLabel;

  @override
  State<WillowView> createState() => _WillowViewState();
}

class _WillowViewState extends State<WillowView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  double _time = 0;
  Duration? _origin;
  Timer? _wake;
  bool _animating = false;
  bool _reduceMotion = false;
  bool _scrolledAway = false;
  ScrollPosition? _scroll;
  final _drops = <LeafDrop>[];
  Rect _moonRect = Rect.zero;
  int _strandSeed = 0;

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_onDrop);
  }

  @override
  void didUpdateWidget(WillowView old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller?.removeListener(_onDrop);
      widget.controller?.addListener(_onDrop);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != _scroll) {
      _scroll?.removeListener(_onScroll);
      _scroll?.isScrollingNotifier.removeListener(_updateAnimating);
      _scroll = scroll
        ?..addListener(_onScroll)
        ..isScrollingNotifier.addListener(_updateAnimating);
    }
    _updateAnimating();
  }

  void _onScroll() {
    final height = context.size?.height;
    final away = height != null && _scroll!.pixels >= height;
    if (away == _scrolledAway) return;
    _scrolledAway = away;
    _updateAnimating();
  }

  /// Runs the clock only while motion is allowed, the scene is in view and
  /// the page is not being scrolled. Holding the scene still mid-scroll keeps
  /// every scroll frame equally cheap, so the scroll stays smooth.
  void _updateAnimating() {
    final scrolling = _scroll?.isScrollingNotifier.value ?? false;
    final run = !_reduceMotion && !_scrolledAway && !scrolling;
    if (run == _animating) return;
    _animating = run;
    if (run) {
      if (!_ticker.isActive) _ticker.start();
    } else {
      _wake?.cancel();
      _wake = null;
      _ticker.stop();
    }
  }

  /// ~30 fps: plenty for slow natural motion. After each frame the ticker is
  /// stopped and restarted by a timer, so no frames at all are requested in
  /// between. (Skipping ticks of a running ticker still made the engine
  /// render every vsync: the 30 fps saved build and paint but not raster.)
  static const _frameGap = Duration(milliseconds: 25);

  void _onTick(Duration _) {
    // The frame clock (not the ticker's elapsed time, which restarts with
    // the ticker) keeps the motion continuous across pauses.
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final origin = _origin ??= now;
    _ticker.stop();
    setState(() {
      _time = (now - origin).inMicroseconds / 1e6;
      _drops.removeWhere((d) => d.endsAt < _time);
    });
    _wake?.cancel();
    _wake = Timer(_frameGap, () {
      _wake = null;
      if (mounted && _animating && !_ticker.isActive) _ticker.start();
    });
  }

  void _onDrop() {
    final reduce = _reduceMotion;
    setState(() {
      _strandSeed = (_strandSeed + 17) % 72;
      // With reduced motion, show the ripple only (no falling movement).
      _drops.add(LeafDrop(_strandSeed, reduce ? _time - LeafDrop.fallSeconds - 0.6 : _time));
    });
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onDrop);
    _scroll?.removeListener(_onScroll);
    _scroll?.isScrollingNotifier.removeListener(_updateAnimating);
    _wake?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.semanticLabel,
      image: true,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapUp: (d) {
          if (widget.onMoonTap != null && _moonRect.inflate(24).contains(d.localPosition)) {
            widget.onMoonTap!();
          }
        },
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: WillowPainter(
              season: widget.season,
              time: _time,
              moonElongation: widget.moonElongation,
              atmosphere: widget.atmosphere,
              drops: List.of(_drops),
              moonRectOut: (r) => _moonRect = r,
            ),
          ),
        ),
      ),
    );
  }
}
