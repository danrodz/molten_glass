/// The `--dart-define` names the example reads when it is built.
abstract final class BuildDefine {
  /// `true` turns Flutter's semantics tree on from the start (web audits).
  static const String enableSemantics = 'MOLTEN_GLASS_ENABLE_SEMANTICS';

  /// `true` prints where every label is, for the contrast measurement.
  static const String accessibilityDump = 'MOLTEN_GLASS_ACCESSIBILITY_DUMP';

  /// `true` turns the glass's adaptive legibility off, for before/after
  /// contrast measurements.
  static const String legibilityOff = 'MOLTEN_GLASS_LEGIBILITY_OFF';
}
