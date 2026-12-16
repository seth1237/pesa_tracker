import 'package:flutter/material.dart';

/// Central design tokens derived from Elevate brand (theme palette).
/// UI-only: values feed presentation; no business logic.
abstract final class ElevateSpace {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;

  static const EdgeInsets page = EdgeInsets.fromLTRB(md, sm, md, xxxl);
  static const EdgeInsets cardPad = EdgeInsets.all(md);
  static const EdgeInsets sheetPad = EdgeInsets.fromLTRB(md, sm, md, md);
}

abstract final class ElevateRadii {
  static const double sm = 8;
  static const double md = 14;
  static const double lg = 18;
  static const double xl = 22;
  static const double pill = 28;

  static BorderRadius get smAll => BorderRadius.circular(sm);
  static BorderRadius get mdAll => BorderRadius.circular(md);
  static BorderRadius get lgAll => BorderRadius.circular(lg);
  static BorderRadius get xlAll => BorderRadius.circular(xl);
  static BorderRadius get pillAll => BorderRadius.circular(pill);
  static const BorderRadius sheetTop =
      BorderRadius.vertical(top: Radius.circular(pill));
}

abstract final class ElevateTouch {
  /// Minimum interactive target (HIG / Material accessibility).
  static const double min = 44;
  static const Size minSize = Size(min, min);
}

abstract final class ElevateMotion {
  static const Duration press = Duration(milliseconds: 120);
  static const Duration color = Duration(milliseconds: 180);
  static const Duration sheet = Duration(milliseconds: 360);
  static const Duration page = Duration(milliseconds: 320);

  /// Spec: cubic-bezier(0.32, 0.72, 0, 1)
  static const Curve emphasized = Cubic(0.32, 0.72, 0, 1);
  static const Curve standard = Curves.easeOutCubic;

  static const double pressScale = 0.97;

  static bool reduce(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  static Duration d(BuildContext context, Duration normal) =>
      reduce(context) ? Duration.zero : normal;

  static Curve c(BuildContext context, [Curve curve = emphasized]) =>
      reduce(context) ? Curves.linear : curve;
}

abstract final class ElevateShadows {
  static List<BoxShadow> nav(bool dark, Color forest) => [
        BoxShadow(
          color: (dark ? Colors.black : forest).withValues(alpha: dark ? 0.4 : 0.08),
          blurRadius: dark ? 18 : 24,
          offset: const Offset(0, 8),
        ),
      ];

  static List<BoxShadow> fab(Color cta) => [
        BoxShadow(
          color: cta.withValues(alpha: 0.35),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ];

  static List<BoxShadow> surface(bool dark, Color forest) => [
        BoxShadow(
          color: (dark ? Colors.black : forest).withValues(alpha: dark ? 0.28 : 0.05),
          blurRadius: dark ? 16 : 20,
          offset: const Offset(0, 8),
        ),
      ];
}

/// Type scale — Plus Jakarta Sans sizes used by elevate* helpers.
abstract final class ElevateType {
  static const double display = 40;
  static const double titleLg = 24;
  static const double title = 18;
  static const double titleSm = 16;
  static const double body = 14;
  static const double bodyLg = 16;
  static const double label = 12;
  static const double labelSm = 11;
}
