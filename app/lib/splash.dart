import 'package:flutter/material.dart';

import 'theme.dart';

/// Dark brand splash: mark rises with a soft lime glow.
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
  late final Animation<double> _glow;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
    _fade = CurvedAnimation(
      parent: _c,
      curve: const Interval(0.0, 0.45, curve: Curves.easeOut),
    );
    _rise = Tween(begin: 22.0, end: 0.0).animate(CurvedAnimation(
      parent: _c,
      curve: const Interval(0.05, 0.55, curve: Curves.easeOutCubic),
    ));
    _glow = Tween(begin: 0.0, end: 1.0).animate(CurvedAnimation(
      parent: _c,
      curve: const Interval(0.3, 1.0, curve: Curves.easeInOut),
    ));
    _c.forward().whenComplete(() async {
      await Future<void>.delayed(const Duration(milliseconds: 240));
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
        return Scaffold(
          backgroundColor: PesaColors.voidBg,
          body: Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: 0.55 * _glow.value,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0, -0.1),
                      radius: 0.85,
                      colors: [
                        PesaColors.lime.withValues(alpha: 0.22),
                        PesaColors.voidBg,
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
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.7),
                            boxShadow: [
                              BoxShadow(
                                color: PesaColors.forest
                                    .withValues(alpha: 0.12 * _glow.value),
                                blurRadius: 28,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: Icon(Icons.north_east_rounded,
                              color: PesaColors.brand, size: 34),
                        ),
                        const SizedBox(height: 22),
                        Text('elevate',
                            style: elevateTitle(
                                size: 32, color: PesaColors.brand)),
                        const SizedBox(height: 10),
                        Text(
                          'Money, clearly',
                          style: elevateLabel(
                              size: 11, color: PesaColors.textMuted),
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
