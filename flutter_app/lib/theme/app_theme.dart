import 'package:flutter/material.dart';

import 'aurora.dart';

export 'aurora.dart';

/// Brand seed: the app's green. The accent is fixed (not taken from the
/// phone's wallpaper) so SpendWise always looks the same.
const Color kBrandSeed = kAccentLight;

/// Semantic colors (income/expense/warning) that adapt to light & dark.
/// Exposed as a [ThemeExtension] so widgets read them from the active theme.
@immutable
class AppSemantic extends ThemeExtension<AppSemantic> {
  final Color positive; // income / under budget / savings
  final Color negative; // expense / over budget
  final Color warning; // nearing budget
  final Color positiveContainer;
  final Color negativeContainer;
  final Color warningContainer;

  const AppSemantic({
    required this.positive,
    required this.negative,
    required this.warning,
    required this.positiveContainer,
    required this.negativeContainer,
    required this.warningContainer,
  });

  // Calm, premium money colours (muted, not neon). Dark containers are
  // translucent tints so they sit naturally on glass.
  static const light = AppSemantic(
    positive: Color(0xFF1E7B4F),
    negative: Color(0xFFB3261E),
    warning: Color(0xFF8A6100),
    positiveContainer: Color(0xFFE3F2EA),
    negativeContainer: Color(0xFFF9DEDC),
    warningContainer: Color(0xFFFBF0D2),
  );

  static const dark = AppSemantic(
    positive: Color(0xFF3DDC97),
    negative: Color(0xFFFF7B72),
    warning: Color(0xFFF2C14E),
    positiveContainer: Color(0x243DDC97),
    negativeContainer: Color(0x24FF7B72),
    warningContainer: Color(0x24F2C14E),
  );

  @override
  AppSemantic copyWith({
    Color? positive,
    Color? negative,
    Color? warning,
    Color? positiveContainer,
    Color? negativeContainer,
    Color? warningContainer,
  }) =>
      AppSemantic(
        positive: positive ?? this.positive,
        negative: negative ?? this.negative,
        warning: warning ?? this.warning,
        positiveContainer: positiveContainer ?? this.positiveContainer,
        negativeContainer: negativeContainer ?? this.negativeContainer,
        warningContainer: warningContainer ?? this.warningContainer,
      );

  @override
  AppSemantic lerp(ThemeExtension<AppSemantic>? other, double t) {
    if (other is! AppSemantic) return this;
    return AppSemantic(
      positive: Color.lerp(positive, other.positive, t)!,
      negative: Color.lerp(negative, other.negative, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      positiveContainer: Color.lerp(positiveContainer, other.positiveContainer, t)!,
      negativeContainer: Color.lerp(negativeContainer, other.negativeContainer, t)!,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t)!,
    );
  }
}

/// Convenience accessors used throughout the UI.
extension AppThemeX on BuildContext {
  ColorScheme get scheme => Theme.of(this).colorScheme;
  TextTheme get texts => Theme.of(this).textTheme;
  AppSemantic get semantic =>
      Theme.of(this).extension<AppSemantic>() ?? AppSemantic.light;
}

ThemeData buildAppTheme(ColorScheme base) {
  final scheme = PremiumTheme.glassify(base);
  final isDark = scheme.brightness == Brightness.dark;
  final gloss = AppGloss.from(scheme);
  // Opaque colour for anything that floats over a scrim (sheets, dialogs,
  // menus) — glass there would be unreadable.
  final solid = scheme.surfaceContainerHigh;
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    canvasColor: solid,
    extensions: [isDark ? AppSemantic.dark : AppSemantic.light, gloss],
    splashFactory: InkSparkle.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: AuroraPageTransitionsBuilder(),
      TargetPlatform.iOS: AuroraPageTransitionsBuilder(),
      TargetPlatform.macOS: AuroraPageTransitionsBuilder(),
      TargetPlatform.linux: AuroraPageTransitionsBuilder(),
      TargetPlatform.windows: AuroraPageTransitionsBuilder(),
      TargetPlatform.fuchsia: AuroraPageTransitionsBuilder(),
    }),
    // Light: white cards with a very soft shadow. Dark: charcoal cards with
    // a hairline edge.
    cardTheme: CardThemeData(
      elevation: isDark ? 0 : 1,
      shadowColor: Colors.black.withValues(alpha: 0.35),
      surfaceTintColor: Colors.transparent,
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: gloss.glassBorder),
      ),
      margin: EdgeInsets.zero,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainer,
      shadowColor: Colors.black.withValues(alpha: 0.2),
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.secondaryContainer,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
          color: s.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
          fontSize: 12,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: s.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant)),
      elevation: 0,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      height: 72,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 50),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 50),
        foregroundColor: scheme.primary,
        side: BorderSide(color: scheme.primary.withValues(alpha: 0.7)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: isDark ? const Color(0xFF15181C) : const Color(0xFFF4F4F6),
      isDense: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      side: BorderSide(color: scheme.outlineVariant),
      backgroundColor: scheme.surfaceContainerLow,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: solid,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: gloss.glassBorder),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: solid,
      modalBackgroundColor: solid,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: solid,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: solid,
      surfaceTintColor: Colors.transparent,
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      menuStyle: MenuStyle(backgroundColor: WidgetStatePropertyAll(solid)),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(backgroundColor: WidgetStatePropertyAll(solid)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: scheme.secondaryContainer,
        selectedForegroundColor: scheme.primary,
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? scheme.onPrimary : null),
      trackColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? scheme.primary : null),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: scheme.surfaceContainerHighest,
      circularTrackColor: scheme.surfaceContainerHighest,
    ),
    textTheme: _minimalText(ThemeData(brightness: scheme.brightness).textTheme),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      space: 1,
      thickness: 1,
    ),
  );
}

/// Slightly bolder headings and larger, tighter numbers for a premium feel.
TextTheme _minimalText(TextTheme t) => t.copyWith(
      headlineMedium: t.headlineMedium
          ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5),
      headlineSmall: t.headlineSmall
          ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
      titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    );
