import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Forest green / cream / gold — Elevate concept palette.
abstract final class PesaColors {
  static const forest = Color(0xFF1B3D2F);
  static const forestDeep = Color(0xFF13291F);
  static const forestSoft = Color(0xFF2F5A45);
  static const gold = Color(0xFFC4A574);
  static const goldDeep = Color(0xFFA8844E);
  static const goldSoft = Color(0xFFE6D3B0);
  static const cream = Color(0xFFF4EFE6);
  static const creamDeep = Color(0xFFE8E0D2);
  static const paper = Color(0xFFFFFBF6);
  static const ink = Color(0xFF1B3D2F);
  static const muted = Color(0xFF6E746A);
  static const rust = Color(0xFF9A5B45);

  // Legacy aliases used across the app.
  static const teal = forest;
  static const tealDeep = forestSoft;
  static const tealDark = forestDeep;
  static const tealSoft = goldSoft;
  static const tealMist = creamDeep;
  static const inkSoft = forestDeep;
  static const paperAlt = cream;
}

TextStyle elevateSerif({
  double size = 22,
  FontWeight weight = FontWeight.w600,
  Color color = PesaColors.ink,
  double height = 1.2,
  double letterSpacing = -0.3,
}) =>
    GoogleFonts.libreBaskerville(
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );

TextStyle elevateSans({
  double size = 14,
  FontWeight weight = FontWeight.w500,
  Color color = PesaColors.ink,
  double height = 1.35,
  double letterSpacing = 0,
}) =>
    GoogleFonts.sourceSans3(
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );

LinearGradient tealHeroGradient({bool dark = false}) => const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [PesaColors.forest, PesaColors.forestDeep],
    );

LinearGradient tealCardGradient() => const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [PesaColors.forestSoft, PesaColors.forest],
    );

LinearGradient tealSoftGradient() => const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [PesaColors.cream, PesaColors.creamDeep],
    );

class GoldUnderline extends StatelessWidget {
  final double width;
  const GoldUnderline({super.key, this.width = 42});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(width, 6),
      painter: _GoldStrokePainter(),
    );
  }
}

class _GoldStrokePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = PesaColors.gold
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(0, size.height * 0.65)
      ..quadraticBezierTo(
        size.width * 0.45,
        size.height * 0.05,
        size.width,
        size.height * 0.55,
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

ThemeData buildPesaTheme() {
  final scheme = ColorScheme(
    brightness: Brightness.light,
    primary: PesaColors.forest,
    onPrimary: Colors.white,
    secondary: PesaColors.gold,
    onSecondary: PesaColors.forestDeep,
    surface: PesaColors.paper,
    onSurface: PesaColors.ink,
    error: PesaColors.rust,
    onError: Colors.white,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: PesaColors.cream,
    textTheme: TextTheme(
      bodyLarge: elevateSans(size: 16),
      bodyMedium: elevateSans(),
      bodySmall: elevateSans(size: 12, color: PesaColors.muted),
      titleLarge: elevateSerif(size: 26),
      titleMedium: elevateSerif(size: 20),
      titleSmall: elevateSerif(size: 16),
      labelLarge: elevateSans(weight: FontWeight.w700),
    ),
    iconTheme: const IconThemeData(color: PesaColors.ink),
    appBarTheme: AppBarTheme(
      backgroundColor: PesaColors.cream,
      foregroundColor: PesaColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: elevateSerif(size: 26, weight: FontWeight.w700),
      iconTheme: const IconThemeData(color: PesaColors.ink),
      actionsIconTheme: const IconThemeData(color: PesaColors.ink),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: PesaColors.gold,
      foregroundColor: PesaColors.forestDeep,
      extendedTextStyle: elevateSans(weight: FontWeight.w700, color: PesaColors.forestDeep),
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    listTileTheme: ListTileThemeData(
      textColor: PesaColors.ink,
      iconColor: PesaColors.forest,
      subtitleTextStyle: elevateSans(size: 13, color: PesaColors.muted),
      titleTextStyle: elevateSans(size: 15, weight: FontWeight.w600),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: PesaColors.paper,
      indicatorColor: PesaColors.creamDeep,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return const IconThemeData(color: PesaColors.forest, size: 24);
        }
        return const IconThemeData(color: PesaColors.muted, size: 24);
      }),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return elevateSans(
          size: 12,
          weight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? PesaColors.forest : PesaColors.muted,
        );
      }),
    ),
    chipTheme: ChipThemeData(
      selectedColor: PesaColors.forest,
      backgroundColor: PesaColors.creamDeep,
      labelStyle: elevateSans(weight: FontWeight.w700, color: PesaColors.ink),
      secondaryLabelStyle:
          elevateSans(weight: FontWeight.w700, color: PesaColors.gold),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: PesaColors.paper,
      titleTextStyle: elevateSerif(size: 20),
      contentTextStyle: elevateSans(),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: PesaColors.paper,
      hintStyle: elevateSans(color: PesaColors.muted),
      labelStyle: elevateSans(color: PesaColors.muted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: PesaColors.forest,
      contentTextStyle: elevateSans(color: Colors.white),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}
