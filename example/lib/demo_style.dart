import 'package:flutter/widgets.dart';

/// The example's colors, named once for every screen.
abstract final class DemoColors {
  static const Color blue = Color(0xFF0A84FF);
  static const Color pink = Color(0xFFFF2D55);
  static const Color white = Color(0xFFFFFFFF);
  static const Color selectedChipTint = Color(0x66FFFFFF);

  /// The app's own color, and the darkest end of the busy page.
  static const Color background = Color(0xFF1B1F3B);

  /// White poster type: the subtitle a little softer than the title.
  static const Color posterSubtitle = Color(0xE6FFFFFF);

  /// The poster patterns drawn over each card's gradient.
  static const Color posterStripe = Color(0x55FFFFFF);
  static const Color posterDot = Color(0xCCFFFFFF);
  static const Color posterChecker = Color(0x40000000);

  /// The dimming behind the checks screen's wrapped and disabled cases.
  static const Color wrapperShade = Color(0x33000000);
}

/// The gradients the backgrounds are painted with.
abstract final class DemoGradients {
  /// The busy page behind the demo and checks screens.
  static const List<Color> page = <Color>[
    DemoColors.background,
    Color(0xFF3A1C71),
    Color(0xFFD76D77),
  ];

  static const List<Color> citrus = <Color>[
    Color(0xFFFF9500),
    Color(0xFFFFCC00),
    Color(0xFF34C759),
  ];
  static const List<Color> ocean = <Color>[
    DemoColors.blue,
    Color(0xFF5AC8FA),
    Color(0xFF30D5C8),
  ];
  static const List<Color> sunset = <Color>[
    DemoColors.pink,
    Color(0xFFAF52DE),
    Color(0xFFFF3B30),
  ];
  static const List<Color> forest = <Color>[
    Color(0xFF1E7B34),
    Color(0xFF8BC34A),
    Color(0xFFFFD60A),
  ];
  static const List<Color> neon = <Color>[
    Color(0xFF5E5CE6),
    Color(0xFFFF375F),
    Color(0xFF64D2FF),
  ];

  /// The quiet sky of the calm screen.
  static const List<Color> sky = <Color>[
    Color(0xFF8EC5FC),
    Color(0xFFB8D8F8),
    Color(0xFFE0C3FC),
  ];
}

/// The paddings and spacings of the example's screens.
abstract final class DemoMetrics {
  /// Around the content of the demo and checks screens.
  static const EdgeInsets screenPadding = EdgeInsets.symmetric(
    horizontal: 16,
    vertical: 8,
  );

  /// Between items of a tight row (the top bar, the chip row).
  static const double itemSpacing = 8;

  /// Between the rows of a section, and between buttons in a row.
  static const double rowSpacing = 10;

  /// Between the cases of the checks screen and the merging group's row.
  static const double sectionSpacing = 12;

  /// Around the content of the calm screen: roomier than [screenPadding],
  /// since a few pieces of glass over a quiet sky are the whole screen.
  static const EdgeInsets calmScreenPadding = EdgeInsets.fromLTRB(
    16,
    24,
    16,
    16,
  );

  /// Between the calm screen's sections, roomier than [sectionSpacing] for
  /// the same reason.
  static const double calmSectionSpacing = 20;

  /// Inside a full-width surface.
  static const EdgeInsets surfacePadding = EdgeInsets.all(16);

  /// Inside a capsule-shaped surface holding a short text.
  static const EdgeInsets capsulePadding = EdgeInsets.symmetric(
    horizontal: 16,
    vertical: 12,
  );

  /// Inside a render-mode chip.
  static const EdgeInsets chipPadding = EdgeInsets.symmetric(
    horizontal: 14,
    vertical: 10,
  );
}

/// Font sizes shared by the example's screens.
abstract final class DemoFontSize {
  static const double body = 15;
  static const double chip = 14;
  static const double caption = 13;
}

/// Line height of the body text inside surfaces.
const double demoBodyLineHeight = 1.3;
