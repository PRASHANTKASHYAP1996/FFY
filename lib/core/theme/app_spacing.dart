import 'package:flutter/widgets.dart';

/// Friendify spacing and shape tokens. Everything sits on a 4-point grid.
class AppSpace {
  const AppSpace._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double section = 32;

  /// Left/right page margin used by every screen.
  static const double gutter = 20;

  /// Content never grows wider than this on tablets.
  static const double maxContentWidth = 520;

  static const EdgeInsets page = EdgeInsets.fromLTRB(gutter, lg, gutter, xxl);
  static const EdgeInsets card = EdgeInsets.all(lg);
}

/// Corner radii: controls 14, cards 20, sheets and hero cards 24.
class AppRadius {
  const AppRadius._();

  static const double tile = 12;
  static const double control = 14;
  static const double card = 20;
  static const double hero = 24;
  static const double pill = 999;
}

/// Standard control heights.
class AppSize {
  const AppSize._();

  static const double buttonLarge = 54;
  static const double button = 48;
  static const double buttonSmall = 40;
  static const double iconTile = 40;
  static const double avatar = 48;
}
