import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Spice & Scale design tokens. Every colour, size, radius, shadow, type
/// style and motion value used by screens comes from this file (through
/// `context.palette`, `context.type` and the static token classes), so the
/// whole app restyles - including dark mode - from one place.

// ---------------------------------------------------------------------------
// Colour
// ---------------------------------------------------------------------------

@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.brightness,
    required this.ink,
    required this.onInk,
    required this.accent,
    required this.onAccent,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceMuted,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.hairline,
    required this.protein,
    required this.fat,
    required this.carbs,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.warningSoft,
    required this.error,
    required this.errorSoft,
    required this.navBar,
    required this.navIcon,
    required this.scrim,
    required this.shadow,
    required this.skeletonBase,
    required this.skeletonHighlight,
    required this.ringTrack,
    required this.onImage,
    required this.onImageInk,
  });

  final Brightness brightness;

  /// Deep forest green brand colour for dark surfaces (primary buttons,
  /// the nav bar, chart lines, user chat bubbles). Not used for body text.
  final Color ink;
  final Color onInk;

  /// Lime/pistachio accent. Active nav item, selected chips, highlight
  /// cards and progress fills only - never a background wash.
  final Color accent;
  final Color onAccent;

  final Color background;
  final Color surface;
  final Color surfaceElevated;

  /// Secondary pills, input fills, ring tracks on white.
  final Color surfaceMuted;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;

  /// Use rarely: spacing separates things, not lines.
  final Color hairline;

  /// Macro colours - rings and bars only.
  final Color protein;
  final Color fat;
  final Color carbs;

  final Color success;
  final Color successSoft;
  final Color warning;
  final Color warningSoft;
  final Color error;
  final Color errorSoft;

  final Color navBar;
  final Color navIcon;
  final Color scrim;
  final Color shadow;
  final Color skeletonBase;
  final Color skeletonHighlight;
  final Color ringTrack;

  /// Circular buttons and pills that sit on top of food photos. They stay
  /// light in both themes because the photo, not the theme, is behind them.
  final Color onImage;
  final Color onImageInk;

  bool get isDark => brightness == Brightness.dark;

  static const light = AppPalette(
    brightness: Brightness.light,
    ink: Color(0xFF0F3D2E),
    onInk: Color(0xFFFFFFFF),
    accent: Color(0xFFDDEFB5),
    onAccent: Color(0xFF030303),
    background: Color(0xFFFAFBFA),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF1F4F2),
    textPrimary: Color(0xFF030303),
    textSecondary: Color(0xFF5F6B65),
    textTertiary: Color(0xFF9CA6A0),
    hairline: Color(0xFFE7ECE9),
    protein: Color(0xFF8DBF5A),
    fat: Color(0xFF5DBFE6),
    carbs: Color(0xFFFF8A6A),
    success: Color(0xFF1F6B47),
    successSoft: Color(0xFFE3F1E8),
    warning: Color(0xFF9A6B1F),
    warningSoft: Color(0xFFF6ECD8),
    error: Color(0xFFB4493F),
    errorSoft: Color(0xFFF7E3E0),
    navBar: Color(0xFF0F3D2E),
    navIcon: Color(0xFF93ADA0),
    scrim: Color(0x52000000),
    shadow: Color(0x120F3D2E),
    skeletonBase: Color(0xFFEEF2EF),
    skeletonHighlight: Color(0xFFF8FAF8),
    ringTrack: Color(0xFFEDF2EE),
    onImage: Color(0xF2FFFFFF),
    onImageInk: Color(0xFF030303),
  );

  static const dark = AppPalette(
    brightness: Brightness.dark,
    ink: Color(0xFFF3F3F5),
    onInk: Color(0xFF0B0B0C),
    accent: Color(0xFFDDEFB5),
    onAccent: Color(0xFF030303),
    background: Color(0xFF0B0B0C),
    surface: Color(0xFF161618),
    surfaceElevated: Color(0xFF1E1E21),
    surfaceMuted: Color(0xFF242428),
    textPrimary: Color(0xFFF3F3F5),
    textSecondary: Color(0xFFA1A1A6),
    textTertiary: Color(0xFF75757B),
    hairline: Color(0xFF2A2A2E),
    protein: Color(0xFF9DCC6B),
    fat: Color(0xFF6CC8EC),
    carbs: Color(0xFFFF9878),
    success: Color(0xFF8CC79A),
    successSoft: Color(0xFF163024),
    warning: Color(0xFFE2B86A),
    warningSoft: Color(0xFF2C2416),
    error: Color(0xFFEE8B80),
    errorSoft: Color(0xFF30191A),
    navBar: Color(0xFF14402F),
    navIcon: Color(0xFF9DB8AA),
    scrim: Color(0x8A000000),
    shadow: Color(0x00000000),
    skeletonBase: Color(0xFF1E1E21),
    skeletonHighlight: Color(0xFF2A2A2E),
    ringTrack: Color(0xFF2A2A2E),
    onImage: Color(0xF2FFFFFF),
    onImageInk: Color(0xFF030303),
  );

  @override
  AppPalette copyWith() => this;

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      brightness: t < 0.5 ? brightness : other.brightness,
      ink: l(ink, other.ink),
      onInk: l(onInk, other.onInk),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      background: l(background, other.background),
      surface: l(surface, other.surface),
      surfaceElevated: l(surfaceElevated, other.surfaceElevated),
      surfaceMuted: l(surfaceMuted, other.surfaceMuted),
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      textTertiary: l(textTertiary, other.textTertiary),
      hairline: l(hairline, other.hairline),
      protein: l(protein, other.protein),
      fat: l(fat, other.fat),
      carbs: l(carbs, other.carbs),
      success: l(success, other.success),
      successSoft: l(successSoft, other.successSoft),
      warning: l(warning, other.warning),
      warningSoft: l(warningSoft, other.warningSoft),
      error: l(error, other.error),
      errorSoft: l(errorSoft, other.errorSoft),
      navBar: l(navBar, other.navBar),
      navIcon: l(navIcon, other.navIcon),
      scrim: l(scrim, other.scrim),
      shadow: l(shadow, other.shadow),
      skeletonBase: l(skeletonBase, other.skeletonBase),
      skeletonHighlight: l(skeletonHighlight, other.skeletonHighlight),
      ringTrack: l(ringTrack, other.ringTrack),
      onImage: l(onImage, other.onImage),
      onImageInk: l(onImageInk, other.onImageInk),
    );
  }

  /// Colour for a macro name ('protein' | 'fat' | 'carbs').
  Color macro(String name) => switch (name) {
    'protein' => protein,
    'fat' => fat,
    _ => carbs,
  };

  /// Colour for a plan pace tier.
  Color tier(String tier) => switch (tier) {
    'gentle' || 'standard' => success,
    'assertive' => warning,
    'maintain' => textSecondary,
    _ => error,
  };
}

// ---------------------------------------------------------------------------
// Type
// ---------------------------------------------------------------------------

/// Type scale (sp). Headings (display, title, headline) are deep green in
/// light mode. Hierarchy comes from size and colour; screens use at
/// most two weights (400 and 500/600).
@immutable
class AppType extends ThemeExtension<AppType> {
  const AppType._(this._p);

  factory AppType.of(AppPalette p) => AppType._(p);

  final AppPalette _p;

  static const String family = 'Inter';
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  TextStyle get display => TextStyle(
    fontFamily: family,
    fontSize: 32,
    height: 1.15,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.5,
    color: _p.ink,
  );
  TextStyle get title => TextStyle(
    fontFamily: family,
    fontSize: 22,
    height: 1.25,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
    color: _p.ink,
  );
  TextStyle get headline => TextStyle(
    fontFamily: family,
    fontSize: 18,
    height: 1.3,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.2,
    color: _p.ink,
  );
  TextStyle get body => TextStyle(
    fontFamily: family,
    fontSize: 15,
    height: 1.45,
    fontWeight: FontWeight.w400,
    color: _p.textPrimary,
  );
  TextStyle get bodySecondary => body.copyWith(color: _p.textSecondary);
  TextStyle get label => TextStyle(
    fontFamily: family,
    fontSize: 13,
    height: 1.3,
    fontWeight: FontWeight.w500,
    color: _p.textPrimary,
  );
  TextStyle get labelSecondary => label.copyWith(color: _p.textSecondary);
  TextStyle get caption => TextStyle(
    fontFamily: family,
    fontSize: 12,
    height: 1.35,
    fontWeight: FontWeight.w400,
    color: _p.textSecondary,
  );

  /// Big numbers (calories, macros): tabular digits so they do not jump
  /// while counting.
  TextStyle number(double size, {FontWeight weight = FontWeight.w600}) =>
      TextStyle(
        fontFamily: family,
        fontSize: size,
        height: 1.05,
        fontWeight: weight,
        letterSpacing: size >= 28 ? -0.8 : -0.2,
        color: _p.textPrimary,
        fontFeatures: tabular,
      );

  /// The smaller, greyed unit next to a number ("200 kcal").
  TextStyle unit([double size = 13]) => TextStyle(
    fontFamily: family,
    fontSize: size,
    fontWeight: FontWeight.w400,
    color: _p.textSecondary,
    fontFeatures: tabular,
  );

  @override
  AppType copyWith() => this;

  @override
  AppType lerp(ThemeExtension<AppType>? other, double t) =>
      other is AppType && t >= 0.5 ? other : this;
}

// ---------------------------------------------------------------------------
// Space, shape, elevation
// ---------------------------------------------------------------------------

/// 4dp grid.
class Space {
  Space._();

  /// Optical nudge only (title to caption); everything else is on 4dp.
  static const double s2 = 2;
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double s32 = 32;
  static const double s40 = 40;

  /// Side padding of every screen.
  static const double screen = 20;
  static const EdgeInsets screenH = EdgeInsets.symmetric(horizontal: screen);

  /// Space left under scrolling content so it clears the floating nav bar.
  static const double navClearance = 112;

  static const double touchTarget = 48;
  static const double buttonHeight = 54;
}

class Radii {
  Radii._();
  static const double card = 24;
  static const double tile = 16;
  static const double sheet = 28;
  static const double pill = 999;

  static const BorderRadius cardR = BorderRadius.all(Radius.circular(card));
  static const BorderRadius tileR = BorderRadius.all(Radius.circular(tile));
  static const BorderRadius pillR = BorderRadius.all(Radius.circular(pill));

  /// Chat bubble corners: round, with a small "tail" corner.
  static const Radius bubble = Radius.circular(20);
  static const Radius bubbleTail = Radius.circular(6);

  static const BorderRadius sheetTop = BorderRadius.vertical(
    top: Radius.circular(sheet),
  );

  /// Continuous ("squircle") corners.
  static OutlinedBorder smooth(double r) =>
      RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(r));
}

class Elevation {
  Elevation._();

  /// Almost flat: one very soft, large-blur shadow (off in dark mode).
  static List<BoxShadow> soft(AppPalette p) => p.isDark
      ? const []
      : [
          BoxShadow(
            color: p.shadow,
            blurRadius: 28,
            offset: const Offset(0, 8),
          ),
        ];

  static List<BoxShadow> floating(AppPalette p) => p.isDark
      ? const []
      : const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 32,
            offset: Offset(0, 10),
          ),
        ];
}

/// Recurring component dimensions.
class Sizes {
  Sizes._();

  /// Rounded-square icon holder in list rows.
  static const double iconChip = 36;

  /// Circular icon holder on cards.
  static const double iconBadge = 44;

  /// Square recipe thumbnail in list rows.
  static const double thumb = 56;

  /// Large avatar on the profile header.
  static const double avatarLarge = 64;

  /// Status dots and bullets.
  static const double dot = 6;
}

class IconSizes {
  IconSizes._();
  static const double nav = 24;
  static const double inline = 20;
  static const double small = 16;
}

// ---------------------------------------------------------------------------
// Motion
// ---------------------------------------------------------------------------

/// A critically-underdamped spring (damping ratio 0.8, medium-low
/// stiffness) expressed as a [Curve], so implicit animations
/// (AnimatedContainer, AnimatedAlign, TweenAnimationBuilder) move with
/// spring physics instead of linear or ease timing.
class SpringCurve extends Curve {
  const SpringCurve({this.dampingRatio = 0.8, this.stiffness = 180});

  final double dampingRatio;
  final double stiffness;

  static const double _settle = 0.75; // seconds simulated over t = 0..1

  @override
  double transformInternal(double t) {
    final sim = SpringSimulation(
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: stiffness,
        ratio: dampingRatio,
      ),
      0,
      1,
      0,
    );
    return sim.x(t * _settle);
  }
}

class Motion {
  Motion._();

  static const Curve spring = SpringCurve();
  static const Curve springSoft = SpringCurve(
    dampingRatio: 0.9,
    stiffness: 140,
  );
  static const Curve enter = Curves.easeOutCubic;

  static const Duration press = Duration(milliseconds: 220);
  static const Duration short = Duration(milliseconds: 240);
  static const Duration medium = Duration(milliseconds: 420);
  static const Duration ring = Duration(milliseconds: 750);
  static const Duration stagger = Duration(milliseconds: 40);
  static const int maxStaggered = 6;

  /// True when the user turned on "Remove animations".
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// [d], or zero when animations are disabled.
  static Duration of(BuildContext context, Duration d) =>
      reduced(context) ? Duration.zero : d;
}

// ---------------------------------------------------------------------------
// Access
// ---------------------------------------------------------------------------

extension DesignTokens on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
  AppType get type =>
      Theme.of(this).extension<AppType>() ?? AppType.of(palette);
}
