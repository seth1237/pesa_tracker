import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'design_tokens.dart';

export 'design_tokens.dart';

/// Active palette. Default is dark (native). Call [PesaColors.useDark] when toggling.
class ElevatePalette {
  final bool isDark;
  final Color voidBg;
  final Color surface;
  final Color surface2;
  final Color text;
  final Color textMuted;
  final Color lime;
  final Color limeDeep;
  final Color forest;
  final Color emerald;
  final Color coral;
  final Color amber;
  final Color line;
  /// Primary brand mark / selected chrome.
  final Color brand;
  /// Filled CTA background (FAB, primary buttons).
  final Color cta;
  /// Text/icon on [cta].
  final Color onCta;
  /// Selected segment / chip fill.
  final Color chipSelected;
  final Color onChipSelected;

  const ElevatePalette({
    required this.isDark,
    required this.voidBg,
    required this.surface,
    required this.surface2,
    required this.text,
    required this.textMuted,
    required this.lime,
    required this.limeDeep,
    required this.forest,
    required this.emerald,
    required this.coral,
    required this.amber,
    required this.line,
    required this.brand,
    required this.cta,
    required this.onCta,
    required this.chipSelected,
    required this.onChipSelected,
  });

  static const dark = ElevatePalette(
    isDark: true,
    voidBg: Color(0xFF080B0A),
    surface: Color(0xFF121815),
    surface2: Color(0xFF1A221E),
    text: Color(0xFFF1F5F0),
    textMuted: Color(0xFF8B968E),
    lime: Color(0xFFC8F560),
    limeDeep: Color(0xFFA8D040),
    forest: Color(0xFFC8F560),
    emerald: Color(0xFF34D39E),
    coral: Color(0xFFFF7A66),
    amber: Color(0xFFF6B94A),
    line: Color(0xFF2A332E),
    brand: Color(0xFFC8F560),
    cta: Color(0xFFC8F560),
    onCta: Color(0xFF080B0A),
    chipSelected: Color(0xFFC8F560),
    onChipSelected: Color(0xFF080B0A),
  );

  static const light = ElevatePalette(
    isDark: false,
    voidBg: Color(0xFFE7EEE9),
    surface: Color(0xF2FFFFFF),
    surface2: Color(0xFFDDE6E0),
    text: Color(0xFF101A14),
    textMuted: Color(0xFF5A6A60),
    lime: Color(0xFFB6E04A),
    limeDeep: Color(0xFF6FA012),
    forest: Color(0xFF173528),
    emerald: Color(0xFF1F9B6E),
    coral: Color(0xFFE25B4A),
    amber: Color(0xFFD49A2A),
    line: Color(0x33173528),
    brand: Color(0xFF173528),
    cta: Color(0xFF173528),
    onCta: Color(0xFFFFFFFF),
    chipSelected: Color(0xFF173528),
    onChipSelected: Color(0xFFFFFFFF),
  );
}

/// Static accessors used across the app — always reflect the active palette.
abstract final class PesaColors {
  static ElevatePalette _p = ElevatePalette.dark;

  static ElevatePalette get palette => _p;
  static bool get isDark => _p.isDark;

  static void useDark(bool dark) {
    _p = dark ? ElevatePalette.dark : ElevatePalette.light;
  }

  static Color get voidBg => _p.voidBg;
  static Color get surface => _p.surface;
  static Color get surface2 => _p.surface2;
  static Color get text => _p.text;
  static Color get textMuted => _p.textMuted;
  static Color get lime => _p.lime;
  static Color get limeDeep => _p.limeDeep;
  static Color get forest => _p.forest;
  static Color get emerald => _p.emerald;
  static Color get coral => _p.coral;
  static Color get amber => _p.amber;
  static Color get line => _p.line;
  static Color get brand => _p.brand;
  static Color get cta => _p.cta;
  static Color get onCta => _p.onCta;
  static Color get chipSelected => _p.chipSelected;
  static Color get onChipSelected => _p.onChipSelected;

  // Legacy aliases
  static Color get forestDeep => voidBg;
  static Color get forestSoft => surface2;
  static Color get gold => lime;
  static Color get goldDeep => limeDeep;
  static Color get goldSoft =>
      isDark ? const Color(0xFF2A3A1C) : const Color(0xFFE4F2C8);
  static Color get cream => voidBg;
  static Color get creamDeep => surface2;
  static Color get paper => surface;
  static Color get ink => text;
  static Color get muted => textMuted;
  static Color get rust => coral;
  static Color get teal => brand;
  static Color get tealDeep => emerald;
  static Color get tealDark => voidBg;
  static Color get tealSoft => goldSoft;
  static Color get tealMist => surface2;
  static Color get inkSoft => textMuted;
  static Color get paperAlt => voidBg;
}

TextStyle elevateDisplay({
  double size = ElevateType.display,
  FontWeight weight = FontWeight.w700,
  Color? color,
  double height = 1.05,
}) =>
    GoogleFonts.plusJakartaSans(
      fontSize: size,
      fontWeight: weight,
      color: color ?? PesaColors.text,
      height: height,
      letterSpacing: size * -0.045,
    );

TextStyle elevateTitle({
  double size = ElevateType.title,
  FontWeight weight = FontWeight.w700,
  Color? color,
}) =>
    GoogleFonts.plusJakartaSans(
      fontSize: size,
      fontWeight: weight,
      color: color ?? PesaColors.text,
      height: 1.2,
      letterSpacing: -0.2,
    );

TextStyle elevateBody({
  double size = ElevateType.body,
  FontWeight weight = FontWeight.w500,
  Color? color,
  double height = 1.35,
}) =>
    GoogleFonts.plusJakartaSans(
      fontSize: size,
      fontWeight: weight,
      color: color ?? PesaColors.text,
      height: height,
      letterSpacing: 0,
    );

TextStyle elevateLabel({
  double size = ElevateType.labelSm,
  FontWeight weight = FontWeight.w600,
  Color? color,
}) =>
    GoogleFonts.plusJakartaSans(
      fontSize: size,
      fontWeight: weight,
      color: color ?? PesaColors.textMuted,
      height: 1.2,
      letterSpacing: 0,
    );

TextStyle elevateSerif({
  double size = 22,
  FontWeight weight = FontWeight.w700,
  Color? color,
  double height = 1.2,
  double letterSpacing = -0.3,
}) =>
    elevateTitle(size: size, weight: weight, color: color);

TextStyle elevateSans({
  double size = 14,
  FontWeight weight = FontWeight.w500,
  Color? color,
  double height = 1.35,
  double letterSpacing = 0,
}) =>
    GoogleFonts.plusJakartaSans(
      fontSize: size,
      fontWeight: weight,
      color: color ?? PesaColors.text,
      height: height,
      letterSpacing: letterSpacing,
    );

class GoldUnderline extends StatelessWidget {
  final double width;
  const GoldUnderline({super.key, this.width = 42});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: 3,
      decoration: BoxDecoration(
        color: PesaColors.brand,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

/// Solid elevated surface for content cards (no blur behind text).
class ElevateSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final BorderRadius borderRadius;
  final Color? color;
  final Border? border;
  final List<BoxShadow>? shadows;
  final VoidCallback? onTap;

  const ElevateSurface({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius = const BorderRadius.all(Radius.circular(ElevateRadii.xl)),
    this.color,
    this.border,
    this.shadows,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = PesaColors.isDark;
    final content = Container(
      padding: padding ?? ElevateSpace.cardPad,
      decoration: BoxDecoration(
        color: color ?? PesaColors.surface,
        borderRadius: borderRadius,
        border: border ??
            Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.06)
                  : PesaColors.line,
              width: 1,
            ),
        boxShadow: shadows ?? ElevateShadows.surface(dark, PesaColors.forest),
      ),
      child: child,
    );
    if (onTap == null) {
      return Padding(padding: margin ?? EdgeInsets.zero, child: content);
    }
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: ElevatePressable(
        onPressed: onTap,
        child: Material(
          color: Colors.transparent,
          borderRadius: borderRadius,
          clipBehavior: Clip.antiAlias,
          child: content,
        ),
      ),
    );
  }
}

/// Press scale feedback (transform only). Interruptible; respects reduced motion.
class ElevatePressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final double scale;
  final String? semanticLabel;
  final bool enabled;

  const ElevatePressable({
    super.key,
    required this.child,
    this.onPressed,
    this.scale = ElevateMotion.pressScale,
    this.semanticLabel,
    this.enabled = true,
  });

  @override
  State<ElevatePressable> createState() => _ElevatePressableState();
}

class _ElevatePressableState extends State<ElevatePressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final reduce = ElevateMotion.reduce(context);
    final enabled = widget.enabled && widget.onPressed != null;
    Widget child = AnimatedScale(
      scale: _down && enabled && !reduce ? widget.scale : 1,
      duration: ElevateMotion.d(context, ElevateMotion.press),
      curve: Curves.easeOut,
      child: widget.child,
    );
    if (widget.semanticLabel != null) {
      child = Semantics(
        button: true,
        enabled: enabled,
        label: widget.semanticLabel,
        child: child,
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapUp: enabled
          ? (_) {
              setState(() => _down = false);
              widget.onPressed?.call();
            }
          : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      child: child,
    );
  }
}

/// Frosted panel — use only for floating nav / chrome, not content body text.
class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final BorderRadius borderRadius;
  final double blur;
  final double? opacity;
  final Color? tint;
  final Border? border;
  final List<BoxShadow>? shadows;

  const GlassPanel({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius = const BorderRadius.all(Radius.circular(ElevateRadii.xl)),
    this.blur = 18,
    this.opacity,
    this.tint,
    this.border,
    this.shadows,
  });

  @override
  Widget build(BuildContext context) {
    final dark = PesaColors.isDark;
    final base = tint ?? (dark ? PesaColors.surface : Colors.white);
    final op = opacity ?? (dark ? 0.78 : 0.62);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadows ?? ElevateShadows.nav(dark, PesaColors.forest),
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              color: base.withValues(alpha: op),
              border: border ??
                  Border.all(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.white.withValues(alpha: 0.72),
                    width: 1.1,
                  ),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: dark
                    ? [
                        PesaColors.surface2.withValues(alpha: 0.9),
                        PesaColors.surface.withValues(alpha: op),
                      ]
                    : [
                        Colors.white
                            .withValues(alpha: (op + 0.18).clamp(0.0, 1.0)),
                        const Color(0xFFF4FAF5).withValues(alpha: op * 0.85),
                      ],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Layout-matched loading placeholder (opacity pulse only).
class ElevateSkeleton extends StatefulWidget {
  final double height;
  final double? width;
  final BorderRadius? borderRadius;

  const ElevateSkeleton({
    super.key,
    required this.height,
    this.width,
    this.borderRadius,
  });

  @override
  State<ElevateSkeleton> createState() => _ElevateSkeletonState();
}

class _ElevateSkeletonState extends State<ElevateSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (ElevateMotion.reduce(context)) {
      _c.value = 0.55;
    } else {
      _c.repeat(reverse: true);
    }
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
      builder: (_, __) {
        final t = ElevateMotion.reduce(context) ? 0.55 : 0.35 + _c.value * 0.35;
        return Opacity(
          opacity: t,
          child: Container(
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              color: PesaColors.surface2,
              borderRadius: widget.borderRadius ?? ElevateRadii.mdAll,
            ),
          ),
        );
      },
    );
  }
}

class ElevateEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;

  const ElevateEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return ElevateSurface(
      padding: const EdgeInsets.symmetric(
        horizontal: ElevateSpace.lg,
        vertical: ElevateSpace.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 36, color: PesaColors.brand),
          const SizedBox(height: ElevateSpace.sm),
          Text(title, style: elevateTitle(size: ElevateType.titleSm), textAlign: TextAlign.center),
          if (body != null) ...[
            const SizedBox(height: ElevateSpace.xs),
            Text(
              body!,
              style: elevateBody(color: PesaColors.textMuted),
              textAlign: TextAlign.center,
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: ElevateSpace.md),
            action!,
          ],
        ],
      ),
    );
  }
}

class ElevateErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;

  const ElevateErrorBanner({
    super.key,
    required this.message,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return ElevateSurface(
      padding: const EdgeInsets.all(ElevateSpace.sm),
      border: Border.all(color: PesaColors.coral.withValues(alpha: 0.45)),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: PesaColors.coral, size: 22),
          const SizedBox(width: ElevateSpace.xs),
          Expanded(
            child: Text(
              message,
              style: elevateBody(size: ElevateType.label, color: PesaColors.text),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
        ],
      ),
    );
  }
}

class MistBackground extends StatelessWidget {
  final Widget child;
  const MistBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final dark = PesaColors.isDark;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: PesaColors.voidBg),
        Positioned(
          top: -80,
          right: -60,
          child: _blob(
            220,
            PesaColors.lime.withValues(alpha: dark ? 0.12 : 0.28),
          ),
        ),
        Positioned(
          top: 180,
          left: -90,
          child: _blob(
            260,
            PesaColors.emerald.withValues(alpha: dark ? 0.08 : 0.16),
          ),
        ),
        Positioned(
          bottom: 120,
          right: -40,
          child: _blob(
            200,
            (dark ? Colors.white : const Color(0xFF173528))
                .withValues(alpha: dark ? 0.03 : 0.07),
          ),
        ),
        child,
      ],
    );
  }

  Widget _blob(double size, Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
        ),
      );
}

void applySystemOverlay(bool dark) {
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: dark ? const Color(0xFF080B0A) : const Color(0xFFE7EEE9),
      systemNavigationBarIconBrightness:
          dark ? Brightness.light : Brightness.dark,
    ),
  );
}

TextStyle _jakarta({
  required double size,
  required FontWeight weight,
  required Color color,
  double height = 1.35,
  double letterSpacing = 0,
}) =>
    GoogleFonts.plusJakartaSans(
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );

/// Builds ThemeData for [dark] without mutating the active [PesaColors] palette.
ThemeData buildPesaTheme({required bool dark}) {
  final p = dark ? ElevatePalette.dark : ElevatePalette.light;
  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: p.cta,
    onPrimary: p.onCta,
    secondary: p.emerald,
    onSecondary: dark ? p.voidBg : Colors.white,
    surface: dark ? p.surface : Colors.white,
    onSurface: p.text,
    error: p.coral,
    onError: dark ? p.voidBg : Colors.white,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.voidBg,
    textTheme: TextTheme(
      bodyLarge: _jakarta(size: 16, weight: FontWeight.w500, color: p.text),
      bodyMedium: _jakarta(size: 14, weight: FontWeight.w500, color: p.text),
      bodySmall:
          _jakarta(size: 12, weight: FontWeight.w500, color: p.textMuted),
      titleLarge: _jakarta(
          size: 24,
          weight: FontWeight.w700,
          color: p.text,
          height: 1.2,
          letterSpacing: -0.2),
      titleMedium: _jakarta(
          size: 18,
          weight: FontWeight.w700,
          color: p.text,
          height: 1.2,
          letterSpacing: -0.2),
      titleSmall: _jakarta(
          size: 16,
          weight: FontWeight.w700,
          color: p.text,
          height: 1.2,
          letterSpacing: -0.2),
      labelLarge: _jakarta(size: 14, weight: FontWeight.w700, color: p.text),
    ),
    iconTheme: IconThemeData(color: p.text),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: p.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: _jakarta(
          size: 22,
          weight: FontWeight.w700,
          color: p.text,
          height: 1.2,
          letterSpacing: -0.2),
      iconTheme: IconThemeData(color: p.text),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: p.cta,
      foregroundColor: p.onCta,
      elevation: 4,
      shape: const CircleBorder(),
    ),
    listTileTheme: ListTileThemeData(
      textColor: p.text,
      iconColor: p.brand,
      subtitleTextStyle:
          _jakarta(size: 12, weight: FontWeight.w500, color: p.textMuted),
      titleTextStyle:
          _jakarta(size: 15, weight: FontWeight.w600, color: p.text),
    ),
    chipTheme: ChipThemeData(
      selectedColor: p.chipSelected,
      backgroundColor: p.surface2,
      labelStyle: _jakarta(size: 14, weight: FontWeight.w600, color: p.text),
      secondaryLabelStyle:
          _jakarta(size: 14, weight: FontWeight.w700, color: p.onChipSelected),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ElevateRadii.pill)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      titleTextStyle: _jakarta(
          size: ElevateType.title,
          weight: FontWeight.w700,
          color: p.text,
          height: 1.2,
          letterSpacing: -0.2),
      contentTextStyle:
          _jakarta(size: ElevateType.body, weight: FontWeight.w500, color: p.text),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ElevateRadii.pill)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      modalElevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: ElevateRadii.sheetTop),
      showDragHandle: true,
      dragHandleColor: p.textMuted.withValues(alpha: 0.45),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.cta,
        foregroundColor: p.onCta,
        disabledBackgroundColor: p.surface2,
        disabledForegroundColor: p.textMuted,
        minimumSize: ElevateTouch.minSize,
        shape: RoundedRectangleBorder(borderRadius: ElevateRadii.mdAll),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.text,
        minimumSize: ElevateTouch.minSize,
        side: BorderSide(color: p.line),
        shape: RoundedRectangleBorder(borderRadius: ElevateRadii.mdAll),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.brand,
        minimumSize: const Size(ElevateTouch.min, 40),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: p.brand,
        minimumSize: ElevateTouch.minSize,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface2,
      hintStyle: _jakarta(size: ElevateType.body, weight: FontWeight.w500, color: p.textMuted),
      labelStyle:
          _jakarta(size: ElevateType.body, weight: FontWeight.w500, color: p.textMuted),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: ElevateSpace.md,
        vertical: ElevateSpace.sm,
      ),
      border: OutlineInputBorder(
        borderRadius: ElevateRadii.mdAll,
        borderSide: BorderSide(color: p.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: ElevateRadii.mdAll,
        borderSide: BorderSide(color: p.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: ElevateRadii.mdAll,
        borderSide: BorderSide(color: p.brand, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: ElevateRadii.mdAll,
        borderSide: BorderSide(color: p.coral),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: dark ? p.surface2 : p.forest,
      contentTextStyle: _jakarta(
          size: ElevateType.body,
          weight: FontWeight.w500,
          color: dark ? p.text : Colors.white),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: ElevateRadii.mdAll),
    ),
    dividerColor: p.line,
    focusColor: p.brand.withValues(alpha: 0.18),
    highlightColor: p.brand.withValues(alpha: 0.08),
    splashColor: p.brand.withValues(alpha: 0.12),
  );
}

/// Sheet enter/exit: 300–400ms emphasized; reverse same direction; reduced-motion off.
AnimationStyle elevateSheetStyle(BuildContext context) {
  if (ElevateMotion.reduce(context)) return AnimationStyle.noAnimation;
  return AnimationStyle(
    duration: ElevateMotion.sheet,
    reverseDuration: ElevateMotion.sheet,
    curve: ElevateMotion.emphasized,
    reverseCurve: ElevateMotion.emphasized,
  );
}

LinearGradient tealHeroGradient({bool dark = false}) => LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: PesaColors.isDark
          ? const [Color(0xFF121815), Color(0xFF080B0A)]
          : const [Color(0xFF1B3D2F), Color(0xFF0F241C)],
    );

LinearGradient tealCardGradient() => LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        PesaColors.surface2,
        PesaColors.surface,
      ],
    );

LinearGradient tealSoftGradient() => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [PesaColors.voidBg, PesaColors.surface],
    );

Color purposeColor(String name) {
  final n = name.toLowerCase();
  if (n.contains('food') || n.contains('shop')) return const Color(0xFFE8A87C);
  if (n.contains('transport')) return const Color(0xFF7EB6FF);
  if (n.contains('bill')) return const Color(0xFFFF7A66);
  if (n.contains('airtime') || n.contains('data')) return const Color(0xFFB794F6);
  if (n.contains('people')) return const Color(0xFF34D39E);
  if (n.contains('cash')) return const Color(0xFFF6B94A);
  if (n.contains('health')) return const Color(0xFFFF6B9D);
  if (n.contains('education') || n.contains('school')) return const Color(0xFF60A5FA);
  if (n.contains('entertain')) return const Color(0xFFA78BFA);
  if (n.contains('saving')) return PesaColors.lime;
  if (n.contains('fee')) return const Color(0xFF94A3B8);
  if (n.contains('income')) return PesaColors.emerald;
  return PesaColors.textMuted;
}
