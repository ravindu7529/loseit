import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

export 'tokens.dart';

/// Builds the light and dark [ThemeData] from the tokens in `tokens.dart`.
///
/// Material You dynamic colour is deliberately not used: the palette is
/// fixed so the brand stays the same on every device.
class AppTheme {
  AppTheme._();

  static const String fontFamily = AppType.family;

  static ThemeData get light => _build(AppPalette.light);
  static ThemeData get dark => _build(AppPalette.dark);

  /// Status-bar / nav-bar style for a given brightness: transparent bars
  /// (edge-to-edge) with icons that contrast with the background.
  static SystemUiOverlayStyle overlayFor(Brightness b) {
    final darkIcons = b == Brightness.light;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
      statusBarIconBrightness: darkIcons ? Brightness.dark : Brightness.light,
      statusBarBrightness: darkIcons ? Brightness.light : Brightness.dark,
      systemNavigationBarIconBrightness: darkIcons
          ? Brightness.dark
          : Brightness.light,
    );
  }

  static ThemeData _build(AppPalette p) {
    final t = AppType.of(p);
    final scheme = ColorScheme(
      brightness: p.brightness,
      primary: p.ink,
      onPrimary: p.onInk,
      secondary: p.accent,
      onSecondary: p.onAccent,
      tertiary: p.accent,
      onTertiary: p.onAccent,
      error: p.error,
      onError: p.surface,
      surface: p.surface,
      onSurface: p.textPrimary,
      onSurfaceVariant: p.textSecondary,
      surfaceContainerLowest: p.surface,
      surfaceContainerLow: p.surface,
      surfaceContainer: p.surfaceElevated,
      surfaceContainerHigh: p.surfaceElevated,
      surfaceContainerHighest: p.surfaceMuted,
      outline: p.hairline,
      outlineVariant: p.hairline,
      shadow: p.shadow,
      scrim: p.scrim,
      inverseSurface: p.ink,
      onInverseSurface: p.onInk,
    );

    final pill = WidgetStatePropertyAll<OutlinedBorder>(
      RoundedSuperellipseBorder(borderRadius: Radii.pillR),
    );
    const btnSize = WidgetStatePropertyAll(Size(64, Space.buttonHeight));
    final btnText = WidgetStatePropertyAll(
      t.body.copyWith(fontWeight: FontWeight.w500, color: null),
    );
    const noOverlay = WidgetStatePropertyAll(Colors.transparent);

    OutlineInputBorder pillBorder([Color? c]) => OutlineInputBorder(
      borderRadius: Radii.pillR,
      borderSide: c == null
          ? BorderSide.none
          : BorderSide(color: c, width: 1.2),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: p.brightness,
      colorScheme: scheme,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: p.background,
      canvasColor: p.background,
      extensions: [p, t],
      // No Material ripples anywhere - pressed states scale instead.
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      textTheme: TextTheme(
        displayLarge: t.display,
        displayMedium: t.display,
        displaySmall: t.title,
        headlineLarge: t.title,
        headlineMedium: t.title,
        headlineSmall: t.headline,
        titleLarge: t.title,
        titleMedium: t.headline,
        titleSmall: t.label,
        bodyLarge: t.body,
        bodyMedium: t.bodySecondary,
        bodySmall: t.caption,
        labelLarge: t.label,
        labelMedium: t.label,
        labelSmall: t.caption,
      ),
      iconTheme: IconThemeData(color: p.textPrimary, size: IconSizes.inline),
      appBarTheme: AppBarTheme(
        backgroundColor: p.background,
        foregroundColor: p.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: overlayFor(p.brightness),
        titleTextStyle: t.headline,
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedSuperellipseBorder(borderRadius: Radii.cardR),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? p.surfaceMuted : p.ink,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? p.textTertiary : p.onInk,
          ),
          overlayColor: noOverlay,
          elevation: const WidgetStatePropertyAll(0),
          minimumSize: btnSize,
          shape: pill,
          textStyle: btnText,
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: Space.s24),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? p.surfaceMuted : p.ink,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? p.textTertiary : p.onInk,
          ),
          overlayColor: noOverlay,
          elevation: const WidgetStatePropertyAll(0),
          shadowColor: const WidgetStatePropertyAll(Colors.transparent),
          minimumSize: btnSize,
          shape: pill,
          textStyle: btnText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStatePropertyAll(p.surface),
          foregroundColor: WidgetStatePropertyAll(p.textPrimary),
          overlayColor: noOverlay,
          side: const WidgetStatePropertyAll(BorderSide.none),
          minimumSize: btnSize,
          shape: pill,
          textStyle: btnText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(p.textPrimary),
          overlayColor: noOverlay,
          minimumSize: const WidgetStatePropertyAll(
            Size(Space.touchTarget, Space.touchTarget),
          ),
          textStyle: WidgetStatePropertyAll(t.label.copyWith(color: null)),
          shape: pill,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          overlayColor: noOverlay,
          foregroundColor: WidgetStatePropertyAll(p.textPrimary),
          minimumSize: const WidgetStatePropertyAll(
            Size(Space.touchTarget, Space.touchTarget),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Space.s20,
          vertical: Space.s16,
        ),
        hintStyle: t.body.copyWith(color: p.textTertiary),
        labelStyle: t.body.copyWith(color: p.textSecondary),
        floatingLabelStyle: t.label.copyWith(color: p.textSecondary),
        helperStyle: t.caption,
        errorStyle: t.caption.copyWith(color: p.error),
        prefixIconColor: p.textSecondary,
        suffixIconColor: p.textSecondary,
        border: pillBorder(),
        enabledBorder: pillBorder(),
        disabledBorder: pillBorder(),
        focusedBorder: pillBorder(p.ink),
        errorBorder: pillBorder(p.error),
        focusedErrorBorder: pillBorder(p.error),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.transparent,
        selectedColor: p.accent,
        disabledColor: p.surfaceMuted,
        labelStyle: t.label,
        secondaryLabelStyle: t.label.copyWith(color: p.onAccent),
        side: BorderSide(color: p.hairline),
        shape: RoundedSuperellipseBorder(borderRadius: Radii.pillR),
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s12,
          vertical: Space.s8,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.onAccent : p.surface,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.accent : p.surfaceMuted,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        overlayColor: noOverlay,
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.ink : Colors.transparent,
        ),
        checkColor: WidgetStatePropertyAll(p.onInk),
        side: BorderSide(color: p.textTertiary, width: 1.5),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
        ),
        overlayColor: noOverlay,
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.ink : p.textTertiary,
        ),
        overlayColor: noOverlay,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.ink,
        inactiveTrackColor: p.surfaceMuted,
        thumbColor: p.ink,
        overlayColor: Colors.transparent,
        trackHeight: 6,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.ink,
        linearTrackColor: p.surfaceMuted,
        circularTrackColor: p.ringTrack,
        linearMinHeight: 6,
        borderRadius: Radii.pillR,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        modalBackgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: p.scrim,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: true,
        dragHandleColor: p.hairline,
        dragHandleSize: const Size(40, 5),
        shape: const RoundedSuperellipseBorder(borderRadius: Radii.sheetTop),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        barrierColor: p.scrim,
        elevation: 0,
        shape: RoundedSuperellipseBorder(borderRadius: Radii.cardR),
        titleTextStyle: t.headline,
        contentTextStyle: t.bodySecondary,
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: p.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: p.surfaceElevated,
        headerForegroundColor: p.textPrimary,
        shape: RoundedSuperellipseBorder(borderRadius: Radii.cardR),
        dayStyle: t.label,
        todayBorder: BorderSide(color: p.ink),
        dayBackgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.accent : null,
        ),
        dayForegroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? p.onAccent
              : s.contains(WidgetState.disabled)
              ? p.textTertiary
              : p.textPrimary,
        ),
        cancelButtonStyle: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(p.textSecondary),
        ),
        confirmButtonStyle: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(p.textPrimary),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.isDark ? p.surfaceElevated : p.ink,
        elevation: 0,
        shape: RoundedSuperellipseBorder(borderRadius: Radii.tileR),
        contentTextStyle: t.label.copyWith(
          color: p.isDark ? p.textPrimary : p.onInk,
          fontWeight: FontWeight.w400,
        ),
        actionTextColor: p.accent,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: p.isDark ? p.surfaceElevated : p.ink,
          borderRadius: Radii.tileR,
        ),
        textStyle: t.caption.copyWith(
          color: p.isDark ? p.textPrimary : p.onInk,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: p.hairline,
        thickness: 0.5,
        space: 1,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: p.textPrimary,
        titleTextStyle: t.body,
        subtitleTextStyle: t.caption,
        minVerticalPadding: Space.s12,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: p.onAccent,
        unselectedLabelColor: p.textSecondary,
        labelStyle: t.label,
        unselectedLabelStyle: t.label,
        indicator: BoxDecoration(color: p.accent, borderRadius: Radii.pillR),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        overlayColor: noOverlay,
        splashFactory: NoSplash.splashFactory,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: p.textPrimary,
        selectionColor: p.accent.withValues(alpha: 0.6),
        selectionHandleColor: p.textPrimary,
      ),
    );
  }
}
