import 'package:flutter/material.dart';

import 'app_palette.dart';

/// Friendify type scale. One family, nine roles. Screens pick a role instead
/// of inventing a size/weight pair, so headings, body and labels look the same
/// everywhere.
///
/// Sizes: 28 · 24 · 20 · 16 · 15 · 14 · 13 · 12 · 11.
/// Weights: 700 for headings, 600 for labels, 400 for reading text.
class AppType {
  const AppType._();

  /// The brand typeface. Loaded by the app theme.
  static const String family = 'Poppins';

  /// Brand name and hero statements.
  static const TextStyle display = TextStyle(
    fontSize: 28,
    height: 1.15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    color: AppPalette.textPrimary,
  );

  /// Page titles.
  static const TextStyle h1 = TextStyle(
    fontSize: 24,
    height: 1.2,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    color: AppPalette.textPrimary,
  );

  /// Card and section titles.
  static const TextStyle h2 = TextStyle(
    fontSize: 20,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    color: AppPalette.textPrimary,
  );

  /// Row titles, names, list headings.
  static const TextStyle title = TextStyle(
    fontSize: 16,
    height: 1.3,
    fontWeight: FontWeight.w600,
    color: AppPalette.textPrimary,
  );

  /// Default reading text.
  static const TextStyle body = TextStyle(
    fontSize: 15,
    height: 1.5,
    fontWeight: FontWeight.w400,
    color: AppPalette.textSecondary,
  );

  /// Secondary reading text under a title.
  static const TextStyle bodySmall = TextStyle(
    fontSize: 13,
    height: 1.45,
    fontWeight: FontWeight.w400,
    color: AppPalette.textSecondary,
  );

  /// Buttons, tabs, chips.
  static const TextStyle label = TextStyle(
    fontSize: 14,
    height: 1.2,
    fontWeight: FontWeight.w600,
    color: AppPalette.textPrimary,
  );

  /// Timestamps, counters, helper notes.
  static const TextStyle caption = TextStyle(
    fontSize: 12,
    height: 1.35,
    fontWeight: FontWeight.w500,
    color: AppPalette.textMuted,
  );

  /// Small capitalised group labels ("LEGAL", "SAFETY").
  static const TextStyle overline = TextStyle(
    fontSize: 11,
    height: 1.3,
    fontWeight: FontWeight.w600,
    letterSpacing: 1.1,
    color: AppPalette.textMuted,
  );

  /// Money and timers: large, tight, tabular so digits do not jump.
  static const TextStyle numeral = TextStyle(
    fontSize: 32,
    height: 1.1,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
    fontFeatures: [FontFeature.tabularFigures()],
    color: AppPalette.textPrimary,
  );
}
