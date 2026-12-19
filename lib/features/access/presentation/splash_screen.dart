import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/theme/app_tokens.dart';
import 'access_brand.dart';
import 'splash_globe.dart';

class StartupGate extends StatefulWidget {
  const StartupGate({
    super.key,
    required this.startup,
    required this.language,
    required this.onReady,
    required this.child,
  });

  final Future<void> startup;
  final AppLanguage language;
  final VoidCallback onReady;
  final Widget child;

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );
  bool _ready = false;
  bool _showSplash = true;

  @override
  void initState() {
    super.initState();
    widget.startup.then((_) => _finish(), onError: (Object _) => _finish());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready && _showSplash && MediaQuery.disableAnimationsOf(context)) {
      _showSplash = false;
      _fade.stop();
    }
  }

  void _finish() {
    if (!mounted) return;
    widget.onReady();
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _ready = true;
      _showSplash = !reducedMotion;
    });
    if (!reducedMotion) {
      _fade.reverse().whenCompleteOrCancel(() {
        if (mounted && _showSplash) setState(() => _showSplash = false);
      });
    }
  }

  @override
  void dispose() {
    _showSplash = false;
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (_ready) KeyedSubtree(key: const ValueKey('app'), child: widget.child),
      if (_showSplash)
        FadeTransition(
          key: const ValueKey('startup'),
          opacity: _fade,
          child: ExcludeSemantics(
            excluding: _ready,
            child: IgnorePointer(
              child: TickerMode(
                enabled: !_ready,
                child: SplashScreen(language: widget.language),
              ),
            ),
          ),
        ),
    ],
  );
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.language});

  final AppLanguage language;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _orbit = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 28),
  );
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
    value: .45,
  );
  late final Animation<Offset> _logoOffset = Tween(
    begin: const Offset(0, .18),
    end: Offset.zero,
  ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(_reveal);
  late final SplashGlobe _globe = SplashGlobe(_orbit);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _orbit.stop();
      _reveal.value = 1;
    } else {
      if (!_orbit.isAnimating) _orbit.repeat();
      _reveal.forward();
    }
  }

  @override
  void dispose() {
    _orbit.dispose();
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final loading = widget.language == AppLanguage.arabic
        ? 'جارٍ تشغيل إندكس لوجيستكس'
        : 'Starting Index Logistics';
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -.22),
                  radius: .83,
                  colors: [
                    dark ? const Color(0xff103c35) : AppTokens.green,
                    AppTokens.navy,
                    dark ? const Color(0xff071d1c) : const Color(0xff0b2e2b),
                  ],
                  stops: const [0, .7, 1],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Semantics(
              liveRegion: true,
              label: loading,
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final globeSize = math.min(
                    math.min(bounds.maxWidth * .91, bounds.maxHeight * .62),
                    430.0,
                  );
                  return SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: bounds.maxHeight),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          ExcludeSemantics(
                            child: SizedBox.square(
                              dimension: globeSize,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  RepaintBoundary(
                                    child: CustomPaint(
                                      painter: SplashGlobeBackdrop(dark: dark),
                                    ),
                                  ),
                                  RepaintBoundary(
                                    child: CustomPaint(
                                      painter: _globe,
                                      willChange:
                                          !MediaQuery.disableAnimationsOf(
                                            context,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          SlideTransition(
                            position: _logoOffset,
                            child: FadeTransition(
                              opacity: _reveal,
                              child: Directionality(
                                textDirection: TextDirection.ltr,
                                child: Material(
                                  type: MaterialType.transparency,
                                  child: Column(
                                    children: [
                                      const AccessBrand(inverse: true),
                                      const SizedBox(height: 13),
                                      Text(
                                        'Connecting Global Trade',
                                        textAlign: TextAlign.center,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              color: AppTokens.gold,
                                              letterSpacing: 1,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
