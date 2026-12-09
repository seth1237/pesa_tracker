import 'package:flutter/material.dart';

import 'theme.dart';

/// White opening screen: Elevate mark rises with a soft growing shadow.
class ElevateSplash extends StatefulWidget {
  final VoidCallback onDone;
  const ElevateSplash({super.key, required this.onDone});

  @override
  State<ElevateSplash> createState() => _ElevateSplashState();
}

class _ElevateSplashState extends State<ElevateSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double> _fade;
  late final Animation<double> _rise;
  late final Animation<double> _shadow;
  late final Animation<double> _glow;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
    _fade = CurvedAnimation(
      parent: _c,
      curve: const Interval(0.0, 0.45, curve: Curves.easeOut),
    );
    _rise = Tween(begin: 28.0, end: 0.0).animate(CurvedAnimation(
      parent: _c,
      curve: const Interval(0.05, 0.55, curve: Curves.easeOutCubic),
    ));
    _shadow = Tween(begin: 0.0, end: 1.0).animate(CurvedAnimation(
      parent: _c,
      curve: const Interval(0.2, 0.75, curve: Curves.easeOut),
    ));
    _glow = Tween(begin: 0.0, end: 1.0).animate(CurvedAnimation(
      parent: _c,
      curve: const Interval(0.35, 1.0, curve: Curves.easeInOut),
    ));
    _c.forward().whenComplete(() async {
      await Future<void>.delayed(const Duration(milliseconds: 280));
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final s = _shadow.value;
        return Scaffold(
          backgroundColor: PesaColors.cream,
          body: Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: 0.45 * _glow.value,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0, -0.15),
                      radius: 0.95,
                      colors: [
                        PesaColors.goldSoft.withValues(alpha: 0.85),
                        PesaColors.cream,
                      ],
                    ),
                  ),
                ),
              ),
              Center(
                child: Opacity(
                  opacity: _fade.value,
                  child: Transform.translate(
                    offset: Offset(0, _rise.value),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 28, vertical: 22),
                          decoration: BoxDecoration(
                            color: PesaColors.paper,
                            borderRadius: BorderRadius.circular(28),
                            boxShadow: [
                              BoxShadow(
                                color: PesaColors.forest
                                    .withValues(alpha: 0.08 + 0.10 * s),
                                blurRadius: 10 + 28 * s,
                                spreadRadius: -2 + 2 * s,
                                offset: Offset(0, 6 + 14 * s),
                              ),
                              BoxShadow(
                                color: PesaColors.gold
                                    .withValues(alpha: 0.12 * s),
                                blurRadius: 40 * s,
                                offset: Offset(0, 18 * s),
                              ),
                            ],
                          ),
                          child: Image.asset(
                            'assets/brand/elevate_mark.png',
                            width: 220,
                            errorBuilder: (_, __, ___) => Text(
                              'elevate',
                              style: elevateSerif(
                                size: 40,
                                weight: FontWeight.w700,
                                color: PesaColors.forest,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 28),
                        Opacity(
                          opacity: (s * 1.2).clamp(0.0, 1.0),
                          child: Text(
                            'Money, clearly',
                            style: elevateSans(
                              color: PesaColors.muted,
                              size: 14,
                              letterSpacing: 1.4,
                              weight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
