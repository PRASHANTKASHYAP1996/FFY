import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Brand palette: warm porcelain surfaces, deep ink text and a jade accent,
/// with pale jade, lavender and sand as quiet supporting tints.
///
/// The accent fields keep their historical `blue*` names so existing screens
/// pick up the brand colour without edits; they now hold jade values.
class AppPalette {
  const AppPalette._();

  // Surfaces
  static const Color pageBg = Color(0xFFFCF9F6);
  static const Color feedBg = Color(0xFFF4EFE9);
  static const Color card = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFEBE5DD);
  static const Color divider = Color(0xFFF0EBE4);

  // Text
  static const Color textPrimary = Color(0xFF243440);
  static const Color textSecondary = Color(0xFF5F6C74);
  static const Color textMuted = Color(0xFF68737A);

  // Accents
  static const Color blue = Color(0xFF16715F);
  static const Color blueDark = Color(0xFF0F5A4B);
  static const Color blueTint = Color(0xFFE2F1EB);
  static const Color blueWash = Color(0xFFE6F2EC); // top-of-page gradient
  static const Color lavender = Color(0xFFE6DFF5);
  static const Color sand = Color(0xFFF5E8D6);
  static const Color rose = Color(0xFFF0668E); // warm touch (like heart)
  static const Color online = Color(0xFF2FA37C);
  static const Color star = Color(0xFFF5A623);

  /// Quiet lift for everyday cards and list rows: a faint, tight shadow that
  /// separates the card from the page without a heavy outline.
  static const List<BoxShadow> cardShadow = [
    BoxShadow(
      color: Color(0x0B2B2118),
      blurRadius: 18,
      offset: Offset(0, 6),
    ),
    BoxShadow(
      color: Color(0x082B2118),
      blurRadius: 3,
      offset: Offset(0, 1),
    ),
  ];

  static BoxDecoration cardDecoration({double radius = 16}) {
    return BoxDecoration(
      color: card,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: border, width: 0.5),
      boxShadow: cardShadow,
    );
  }

  /// Soft, low-contrast lift for primary surfaces (form cards, sheets). Keeps
  /// the UI airy: depth comes from a wide, faint shadow rather than a border.
  static const List<BoxShadow> softShadow = [
    BoxShadow(
      color: Color(0x0F2B2118),
      blurRadius: 28,
      offset: Offset(0, 10),
    ),
    BoxShadow(
      color: Color(0x0A2B2118),
      blurRadius: 4,
      offset: Offset(0, 1),
    ),
  ];

  static BoxDecoration elevatedCardDecoration({double radius = 20}) {
    return BoxDecoration(
      color: card,
      borderRadius: BorderRadius.circular(radius),
      boxShadow: softShadow,
    );
  }

  /// System bars on light screens: transparent status bar with dark icons,
  /// and a navigation bar that blends into the page with dark buttons.
  /// Contrast enforcement is off so Android does not paint a grey scrim
  /// behind the 3-button navigation bar.
  static const SystemUiOverlayStyle overlayLight = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: pageBg,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );

  /// System bars on the dark call screens: light icons over the gradient.
  static const SystemUiOverlayStyle overlayCall = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Color(0xFF16715F),
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
  );

  // Immersive call screens: a calm deep-jade gradient with light content on top.
  // Purpose-built for the ringing + live-call screens (not the light surfaces).
  static const LinearGradient callGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF0A3A31), Color(0xFF0F5446), Color(0xFF16715F)],
  );
  static const Color callAccent = Color(0xFFBFE6D9); // light jade on gradient
  static const Color callSuccess = Color(0xFF6FE0BE); // light green
  static const Color callDanger = Color(0xFFFF6B6B); // light red

  /// Frosted translucent card used on top of [callGradient].
  static BoxDecoration callCardDecoration({double radius = 18}) {
    return BoxDecoration(
      color: Colors.white.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
    );
  }
}
