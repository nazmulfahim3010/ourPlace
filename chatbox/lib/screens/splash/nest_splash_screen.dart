import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:chatbox/widgets/nest_logo.dart';

/// Animated NEST splash screen that cross-fades to [child] once both the
/// intro sequence (or reduced-motion fade) and [isReady] complete.
class NestSplashScreen extends StatefulWidget {
  final Widget child;
  final bool isReady;

  const NestSplashScreen({
    super.key,
    required this.child,
    this.isReady = true,
  });

  @override
  State<NestSplashScreen> createState() => _NestSplashScreenState();
}

class _NestSplashScreenState extends State<NestSplashScreen>
    with TickerProviderStateMixin {
  static const Duration _introDuration = Duration(milliseconds: 1600);
  static const Duration _reduceFadeDuration = Duration(milliseconds: 250);
  static const Duration _crossFadeDuration = Duration(milliseconds: 250);

  late final AnimationController _introController;
  late final AnimationController _pulseController;

  bool _reduceMotion = false;
  bool _introDone = false;
  bool _showChild = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _introController = AnimationController(vsync: this, duration: _introDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _onIntroCompleted();
        }
      });
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (!_initialized) {
      _initialized = true;
      _reduceMotion = disableAnimations;
      _introController.duration =
          _reduceMotion ? _reduceFadeDuration : _introDuration;
      _introController.forward();
    } else if (_reduceMotion != disableAnimations) {
      _reduceMotion = disableAnimations;
    }
  }

  @override
  void didUpdateWidget(NestSplashScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isReady && widget.isReady && _introDone && !_showChild) {
      _transitionToChild();
    }
  }

  void _onIntroCompleted() {
    if (!mounted) return;
    _introDone = true;
    if (widget.isReady) {
      _transitionToChild();
    } else if (!_reduceMotion) {
      _pulseController.repeat(reverse: true);
    }
  }

  void _transitionToChild() {
    _pulseController.stop();
    if (mounted && !_showChild) {
      setState(() => _showChild = true);
    }
  }

  @override
  void dispose() {
    _introController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  double _intervalValue(double startSec, double endSec, Curve curve) {
    final t = _introController.value;
    final start = startSec / 1.6;
    final end = endSec / 1.6;
    if (t <= start) return 0.0;
    if (t >= end) return 1.0;
    return curve.transform(((t - start) / (end - start)).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: _crossFadeDuration,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: _showChild
          ? KeyedSubtree(key: const ValueKey('splash_child'), child: widget.child)
          : KeyedSubtree(
              key: const ValueKey('splash_overlay'),
              child: _buildSplashBody(context),
            ),
    );
  }

  Widget _buildSplashBody(BuildContext context) {
    return Scaffold(
      backgroundColor: NestLogo.backgroundColor,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final shortest = math.min(constraints.maxWidth, constraints.maxHeight);
            final logoSize = shortest.clamp(120.0, 420.0) * 0.42;
            final titleSize = (shortest * 0.11).clamp(32.0, 52.0);
            final taglineSize = (shortest * 0.042).clamp(14.0, 18.0);

            return AnimatedBuilder(
              animation: Listenable.merge([_introController, _pulseController]),
              builder: (context, _) {
                final pulseScale = _pulseController.isAnimating
                    ? 1.0 + 0.05 * Curves.easeInOut.transform(_pulseController.value)
                    : 1.0;

                if (_reduceMotion) {
                  final fade = Curves.easeOut.transform(_introController.value);
                  return Opacity(
                    opacity: fade,
                    child: _buildLayout(
                      logoSize: logoSize,
                      titleSize: titleSize,
                      taglineSize: taglineSize,
                      ringProgress: const [1.0, 1.0, 1.0, 1.0],
                      eggScale: 1.0,
                      keyholeOpacity: 1.0,
                      keyholeRotation: 0.0,
                      titleOpacity: 1.0,
                      titleOffsetY: 0.0,
                      subtitleOpacity: 1.0,
                    ),
                  );
                }

                // 0.0-0.8s: rings draw in inside-out, each starting 0.1s after the last.
                final rings = [
                  _intervalValue(0.0, 0.5, Curves.easeOut),
                  _intervalValue(0.1, 0.6, Curves.easeOut),
                  _intervalValue(0.2, 0.7, Curves.easeOut),
                  _intervalValue(0.3, 0.8, Curves.easeOut),
                ];

                // 0.7-1.0s: egg scales from 0.6 to 1 with a gentle bounce.
                final eggT = _intervalValue(0.7, 1.0, Curves.easeOutBack);
                final eggScale =
                    (_introController.value < 0.7 / 1.6 ? 0.0 : (0.6 + 0.4 * eggT)) *
                        pulseScale;

                // 0.9-1.1s: keyhole fades in and turns slightly like a lock closing.
                final keyholeT = _intervalValue(0.9, 1.1, Curves.easeOut);
                final keyholeRotation = -0.28 * (1.0 - keyholeT);

                // 1.0-1.4s: "NEST" fades in and slides up 12px.
                final titleT = _intervalValue(1.0, 1.4, Curves.easeOut);

                // 1.2-1.6s: tagline and bottom text fade in.
                final subtitleT = _intervalValue(1.2, 1.6, Curves.easeOut);

                return _buildLayout(
                  logoSize: logoSize,
                  titleSize: titleSize,
                  taglineSize: taglineSize,
                  ringProgress: rings,
                  eggScale: eggScale,
                  keyholeOpacity: keyholeT,
                  keyholeRotation: keyholeRotation,
                  titleOpacity: titleT,
                  titleOffsetY: 12.0 * (1.0 - titleT),
                  subtitleOpacity: subtitleT,
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildLayout({
    required double logoSize,
    required double titleSize,
    required double taglineSize,
    required List<double> ringProgress,
    required double eggScale,
    required double keyholeOpacity,
    required double keyholeRotation,
    required double titleOpacity,
    required double titleOffsetY,
    required double subtitleOpacity,
  }) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                NestLogo(
                  size: logoSize,
                  ringProgress: ringProgress,
                  eggScale: eggScale,
                  keyholeOpacity: keyholeOpacity,
                  keyholeRotationRadians: keyholeRotation,
                ),
                const SizedBox(height: 14),
                Opacity(
                  opacity: titleOpacity.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, titleOffsetY),
                    child: Text(
                      'NEST',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Nunito',
                        fontSize: titleSize,
                        fontWeight: FontWeight.w900,
                        fontVariations: const [FontVariation('wght', 900)],
                        letterSpacing: 10,
                        color: const Color(0xFFF6F1E7),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Opacity(
                  opacity: subtitleOpacity.clamp(0.0, 1.0),
                  child: Text(
                    'Only yours. Only theirs.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Nunito',
                      fontSize: taglineSize,
                      fontWeight: FontWeight.w600,
                      fontVariations: const [FontVariation('wght', 600)],
                      color: const Color(0xFFA9D8CF),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 24,
          right: 24,
          bottom: 20,
          child: Center(
            child: Opacity(
              opacity: subtitleOpacity.clamp(0.0, 1.0),
              child: const Text(
                'Opening your nest…',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontVariations: [FontVariation('wght', 600)],
                  color: Color(0xFFA9D8CF),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Wraps [AuthGate] with [NestSplashScreen], tracking first auth-stream readiness.
class NestSplashGate extends StatefulWidget {
  final Stream<dynamic> readinessStream;
  final Widget child;

  const NestSplashGate({
    super.key,
    required this.readinessStream,
    required this.child,
  });

  @override
  State<NestSplashGate> createState() => _NestSplashGateState();
}

class _NestSplashGateState extends State<NestSplashGate> {
  StreamSubscription<dynamic>? _sub;
  bool _isReady = false;

  @override
  void initState() {
    super.initState();
    _sub = widget.readinessStream.listen(
      (_) {
        if (mounted && !_isReady) {
          setState(() => _isReady = true);
        }
      },
      onError: (_) {
        if (mounted && !_isReady) {
          setState(() => _isReady = true);
        }
      },
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NestSplashScreen(
      isReady: _isReady,
      child: widget.child,
    );
  }
}
