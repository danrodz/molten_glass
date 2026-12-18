import 'build_defines.dart';

/// Whether the example's glass adapts its labels for legibility (the
/// package default); off when built with [BuildDefine.legibilityOff] set to
/// `true`, to see the glass without it.
const bool exampleLegibility = !bool.fromEnvironment(BuildDefine.legibilityOff);
