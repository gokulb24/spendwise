import 'package:flutter/material.dart';

/// SpendWise's clean, minimal theme.
///
/// Neutral surfaces (near-white / charcoal) do the heavy lifting; the phone's
/// Material You accent is used sparingly for highlights. No gradients, glass
/// or glow.
class PremiumTheme {
  PremiumTheme._();

  /// Keeps the dynamic accent colours but replaces every surface with a
  /// neutral tone, so the app reads as calm and premium.
  static ColorScheme glassify(ColorScheme s) {
    final dark = s.brightness == Brightness.dark;
    return dark
        ? s.copyWith(
            surface: const Color(0xFF0E0E10),
            onSurface: const Color(0xFFF4F4F5),
            onSurfaceVariant: const Color(0xFFA1A1AA),
            surfaceContainerLowest: const Color(0xFF121214),
            surfaceContainerLow: const Color(0xFF1A1A1D),
            surfaceContainer: const Color(0xFF151517),
            surfaceContainerHigh: const Color(0xFF222226),
            surfaceContainerHighest: const Color(0xFF2A2A2F),
            outline: const Color(0xFF52525B),
            outlineVariant: const Color(0xFF2A2A2E),
            secondaryContainer: s.primary.withValues(alpha: 0.16),
            onSecondaryContainer: s.primary,
          )
        // Light grey: a soft cool-grey page with white cards on top (the
        // look of Google's own apps), grey bottom bar and input fields.
        : s.copyWith(
            surface: const Color(0xFFECEEF1),
            onSurface: const Color(0xFF1B1C1F),
            onSurfaceVariant: const Color(0xFF5F6368),
            surfaceContainerLowest: Colors.white,
            surfaceContainerLow: Colors.white,
            surfaceContainer: const Color(0xFFF4F5F7),
            surfaceContainerHigh: Colors.white,
            surfaceContainerHighest: const Color(0xFFE1E4E8),
            outline: const Color(0xFF9AA0A6),
            outlineVariant: const Color(0xFFDADDE2),
            secondaryContainer: s.primary.withValues(alpha: 0.10),
            onSecondaryContainer: s.primary,
          );
  }
}

/// Glossy finishing touches, all computed from the active scheme.
@immutable
class AppGloss extends ThemeExtension<AppGloss> {
  final List<Color> heroColors; // tonal gradient for hero / header cards
  final Color onHero; // text & icons on the hero gradient
  final Color heroShadow; // soft glow under hero cards
  final List<Color> backdrop; // page background gradient
  final Color glow; // single soft light behind content
  final Color glassBorder; // hairline around glass cards
  final Color sheen; // top highlight on glass cards

  const AppGloss({
    required this.heroColors,
    required this.onHero,
    required this.heroShadow,
    required this.backdrop,
    required this.glow,
    required this.glassBorder,
    required this.sheen,
  });

  factory AppGloss.from(ColorScheme s) {
    final dark = s.brightness == Brightness.dark;
    // Hero cards are a solid "black card" (like a premium bank card) in both
    // modes; everything else is flat.
    final card = dark ? const Color(0xFF1F1F23) : const Color(0xFF111113);
    return AppGloss(
      heroColors: [card, card],
      onHero: Colors.white,
      heroShadow: dark
          ? Colors.transparent
          : Colors.black.withValues(alpha: 0.12),
      backdrop: [s.surface, s.surface, s.surface],
      glow: Colors.transparent,
      glassBorder: dark ? const Color(0xFF2A2A2E) : Colors.transparent,
      sheen: Colors.transparent,
    );
  }

  LinearGradient get hero => LinearGradient(
        colors: heroColors,
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );

  @override
  AppGloss copyWith() => this;

  @override
  AppGloss lerp(ThemeExtension<AppGloss>? other, double t) {
    if (other is! AppGloss) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    List<Color> l(List<Color> a, List<Color> b) =>
        [for (var i = 0; i < a.length; i++) c(a[i], b[i])];
    return AppGloss(
      heroColors: l(heroColors, other.heroColors),
      onHero: c(onHero, other.onHero),
      heroShadow: c(heroShadow, other.heroShadow),
      backdrop: l(backdrop, other.backdrop),
      glow: c(glow, other.glow),
      glassBorder: c(glassBorder, other.glassBorder),
      sheen: c(sheen, other.sheen),
    );
  }
}

/// The page background: a tonal gradient with one soft glow at the top.
class AuroraBackdrop extends StatelessWidget {
  final Widget child;
  const AuroraBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final g = context.gloss;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: g.backdrop,
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -180,
            right: -140,
            width: 420,
            height: 420,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                      colors: [g.glow, g.glow.withValues(alpha: 0)]),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Gives every full-screen page the backdrop (so transparent scaffolds never
/// show the previous page through them mid-transition).
class AuroraPageTransitionsBuilder extends PageTransitionsBuilder {
  const AuroraPageTransitionsBuilder();
  static const _inner = ZoomPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      _inner.buildTransitions(route, context, animation, secondaryAnimation,
          AuroraBackdrop(child: child));
}

extension AppGlossX on BuildContext {
  AppGloss get gloss =>
      Theme.of(this).extension<AppGloss>() ??
      AppGloss.from(Theme.of(this).colorScheme);
}
