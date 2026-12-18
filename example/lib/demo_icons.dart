import 'package:flutter/widgets.dart';

/// The Material Icons code points the example uses (it depends on neither
/// material nor cupertino, see the package README).
abstract final class DemoIcons {
  /// The icon font every example icon comes from.
  static const String fontFamily = 'MaterialIcons';

  static const IconData back = IconData(
    0xe094,
    fontFamily: fontFamily,
    matchTextDirection: true,
  );
  static const IconData share = IconData(0xe34d, fontFamily: fontFamily);
  static const IconData more = IconData(0xe402, fontFamily: fontFamily);
  static const IconData favorite = IconData(0xe25b, fontFamily: fontFamily);
  static const IconData add = IconData(0xe047, fontFamily: fontFamily);
  static const IconData bookmark = IconData(0xe0f1, fontFamily: fontFamily);
  static const IconData play = IconData(0xe4cb, fontFamily: fontFamily);
  static const IconData home = IconData(0xe318, fontFamily: fontFamily);
  static const IconData explore = IconData(0xe248, fontFamily: fontFamily);
  static const IconData music = IconData(0xe415, fontFamily: fontFamily);
  static const IconData person = IconData(0xe491, fontFamily: fontFamily);
  static const IconData search = IconData(0xe567, fontFamily: fontFamily);
}
