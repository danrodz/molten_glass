import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'build_defines.dart';
import 'demo_icons.dart';

/// Whether the example prints where every label is, so each label's contrast
/// can be measured from a screenshot of the same moment. Off unless built
/// with [BuildDefine.accessibilityDump] set to `true`.
const bool accessibilityDumpEnabled = bool.fromEnvironment(
  BuildDefine.accessibilityDump,
);

/// The word every dump line starts with, so a reader of the app log can find
/// the dump.
const String accessibilityDumpPrefix = 'ACCESSIBILITYDUMP';

/// The keys of the dump's JSON.
abstract final class AccessibilityDumpKey {
  /// Physical pixels per logical pixel.
  static const String devicePixelRatio = 'devicePixelRatio';

  /// Whether high contrast is enabled.
  static const String highContrast = 'highContrast';

  /// The visible items captured in this frame.
  static const String items = 'items';

  /// The label text or icon identifier.
  static const String text = 'text';

  /// The full label bounds.
  static const String rect = 'rect';

  /// The label bounds after clipping.
  static const String visibleRect = 'visibleRect';

  /// The label color in ARGB.
  static const String color = 'color';

  /// The number of distinct colors in the label.
  static const String colorCount = 'colorCount';

  /// The resolved widget opacity.
  static const String opacity = 'opacity';

  /// The scaled font size in logical pixels.
  static const String fontSize = 'fontSize';

  /// Whether the label uses bold type.
  static const String bold = 'bold';

  /// Whether the item represents an icon.
  static const String isIcon = 'isIcon';

  /// Whether the item sits on glass.
  static const String onGlass = 'onGlass';

  /// The bounds of the glass surface under the item.
  static const String glassRect = 'glassRect';

  /// Whether the control is disabled.
  static const String disabled = 'disabled';
}

/// How an icon is named in the dump: this prefix and its code point in hex.
const String accessibilityDumpIconTextPrefix = 'icon U+';

const Duration _settleDelay = Duration(milliseconds: 700);

// What a Text without a size or weight is drawn with.
const double _defaultFontSize = 14;

/// The weight from which text counts as bold for WCAG's large-text rule (the
/// package classifies labels with the same weight).
const int accessibilityDumpBoldFontWeight = 700;

// The package's element render object is private API; the dump finds it by
// type name to report the glass box a label sits on.
const String _glassMemberTypeName = 'RenderGlassMember';

const int _hexadecimalRadix = 16;

/// After the screen has been still for a moment, prints one line with every
/// text and icon on screen: its box and the part of it not clipped away
/// (logical pixels, screen coordinates), its declared color and how many
/// colors its text is declared in, the opacity it is drawn with, the size it
/// is drawn at, whether it is in a disabled control, and the glass box it
/// sits on; plus whether the system asks for more contrast.
class AccessibilityDumper {
  AccessibilityDumper._();

  static Timer? _settleTimer;
  static String? _lastDump;
  static bool _started = false;
  static int _dumpNumber = 0;
  // Tells dumps from different runs (hot restarts) apart in one log.
  static final int _runStamp = DateTime.now().millisecondsSinceEpoch;
  static const int _chunkLength = 600;

  /// Starts dumping when [accessibilityDumpEnabled].
  static void startIfEnabled() {
    if (!accessibilityDumpEnabled || _started) return;
    _started = true;
    SchedulerBinding.instance.addPersistentFrameCallback((Duration _) {
      _settleTimer?.cancel();
      _settleTimer = Timer(_settleDelay, _dump);
    });
  }

  static void _dump() {
    final List<Map<String, Object?>> items = <Map<String, Object?>>[];
    double devicePixelRatio = 1;
    for (final RenderView view in RendererBinding.instance.renderViews) {
      devicePixelRatio = view.configuration.devicePixelRatio;
      _visit(view, items);
    }
    final String dump = jsonEncode(<String, Object?>{
      AccessibilityDumpKey.devicePixelRatio: devicePixelRatio,
      AccessibilityDumpKey.highContrast:
          PlatformDispatcher.instance.accessibilityFeatures.highContrast,
      AccessibilityDumpKey.items: items,
    });
    if (dump == _lastDump) return;
    _lastDump = dump;
    _dumpNumber += 1;
    // Logs cut long lines, so the dump goes out in numbered chunks:
    // "<prefix> <dump> <part>/<parts> <text>".
    final int parts = (dump.length / _chunkLength).ceil();
    for (int part = 0; part < parts; part++) {
      final int start = part * _chunkLength;
      final int end = (start + _chunkLength).clamp(0, dump.length);
      debugPrint(
        '$accessibilityDumpPrefix $_runStamp-$_dumpNumber ${part + 1}/$parts '
        '${dump.substring(start, end)}',
        wrapWidth: null,
      );
    }
  }

  static void _visit(
    final RenderObject node,
    final List<Map<String, Object?>> items,
  ) {
    if (node is RenderParagraph && node.hasSize && node.attached) {
      final Map<String, Object?>? item = describe(node);
      if (item != null) items.add(item);
      return;
    }
    node.visitChildren((final RenderObject child) => _visit(child, items));
  }

  /// The dump's entry for [paragraph], or null when it isn't on screen.
  @visibleForTesting
  static Map<String, Object?>? describe(final RenderParagraph paragraph) {
    // The transform to the view is in logical pixels.
    final Rect logical = MatrixUtils.transformRect(
      paragraph.getTransformTo(null),
      Offset.zero & paragraph.size,
    );
    final RenderView? view = _viewOf(paragraph);
    if (view == null) return null;
    final Size screen = view.size;
    if (!logical.overlaps(Offset.zero & screen)) return null;
    final Rect visible = _visibleRect(paragraph, logical);
    if (visible.isEmpty) return null;
    final TextStyle? style = paragraph.text.style;
    final Set<Color?> colors = <Color?>{};
    _collectDeclaredColors(paragraph.text, null, colors);
    final Set<Color> declared = colors.whereType<Color>().toSet();
    final String text = paragraph.text.toPlainText();
    final bool isIcon = style?.fontFamily == DemoIcons.fontFamily;
    final List<double>? glass = _glassRect(paragraph);
    return <String, Object?>{
      AccessibilityDumpKey.text: isIcon ? _iconName(text) : text,
      AccessibilityDumpKey.rect: _encode(logical),
      AccessibilityDumpKey.visibleRect: _encode(visible),
      AccessibilityDumpKey.color: _singleColor(colors)?.toARGB32(),
      AccessibilityDumpKey.colorCount: declared.length,
      AccessibilityDumpKey.opacity: _effectiveOpacity(paragraph),
      AccessibilityDumpKey.fontSize: paragraph.textScaler.scale(
        style?.fontSize ?? _defaultFontSize,
      ),
      AccessibilityDumpKey.bold:
          (style?.fontWeight?.value ?? FontWeight.normal.value) >=
          accessibilityDumpBoldFontWeight,
      AccessibilityDumpKey.isIcon: isIcon,
      AccessibilityDumpKey.onGlass: glass != null,
      AccessibilityDumpKey.glassRect: glass,
      AccessibilityDumpKey.disabled: _isInDisabledControl(paragraph),
    };
  }

  /// Adds the color each run of [span]'s text is declared in to [colors],
  /// every span inheriting its parent's; null for text with none declared.
  /// Widgets inside the text are paragraphs of their own, dumped apart.
  static void _collectDeclaredColors(
    final InlineSpan span,
    final Color? inherited,
    final Set<Color?> colors,
  ) {
    if (span is! TextSpan) return;
    final Color? color = span.style?.color ?? inherited;
    final String? text = span.text;
    if (text != null && text.isNotEmpty) colors.add(color);
    for (final InlineSpan child in span.children ?? const <InlineSpan>[]) {
      _collectDeclaredColors(child, color, colors);
    }
  }

  /// The one color all of the text is declared in, or null when there are
  /// several or some text has none: such a label can't be measured by one
  /// color.
  static Color? _singleColor(final Set<Color?> colors) {
    if (colors.length != 1) return null;
    return colors.single;
  }

  /// Whether the label is inside a control its semantics mark disabled: the
  /// nearest ancestor that says enabled or not decides. A label that is only
  /// faded is judged as a readable one.
  static bool _isInDisabledControl(final RenderObject node) {
    RenderObject? current = node.parent;
    while (current != null) {
      if (current is SemanticsAnnotationsMixin) {
        final bool? enabled = current.properties.enabled;
        if (enabled != null) return !enabled;
      }
      current = current.parent;
    }
    return false;
  }

  static String _iconName(final String text) {
    final String codePoint = text.runes.first.toRadixString(_hexadecimalRadix);
    return '$accessibilityDumpIconTextPrefix$codePoint';
  }

  static List<double> _encode(final Rect rect) {
    return <double>[rect.left, rect.top, rect.width, rect.height];
  }

  /// [logical] cut down by every clip its ancestors paint it through (scroll
  /// viewports, clip widgets), in screen coordinates.
  static Rect _visibleRect(final RenderObject node, final Rect logical) {
    Rect visible = logical;
    RenderObject child = node;
    RenderObject? parent = node.parent;
    while (parent != null) {
      final Rect? clip = parent.describeApproximatePaintClip(child);
      if (clip != null) {
        final Rect clipOnScreen = MatrixUtils.transformRect(
          parent.getTransformTo(null),
          clip,
        );
        visible = visible.intersect(clipOnScreen);
        if (visible.isEmpty) return Rect.zero;
      }
      child = parent;
      parent = parent.parent;
    }
    return visible;
  }

  static RenderView? _viewOf(final RenderObject node) {
    RenderObject? current = node;
    while (current != null) {
      if (current is RenderView) return current;
      current = current.parent;
    }
    return null;
  }

  static double _effectiveOpacity(final RenderObject node) {
    double opacity = 1;
    RenderObject? current = node.parent;
    while (current != null) {
      if (current is RenderOpacity) opacity *= current.opacity;
      if (current is RenderAnimatedOpacity) {
        opacity *= current.opacity.value;
      }
      current = current.parent;
    }
    return opacity;
  }

  /// The box of the glass element the label sits on, in logical screen
  /// pixels, or null when it isn't on glass.
  static List<double>? _glassRect(final RenderObject node) {
    RenderObject? current = node.parent;
    while (current != null) {
      if (current.runtimeType.toString() == _glassMemberTypeName &&
          current is RenderBox &&
          current.hasSize) {
        final Rect box = MatrixUtils.transformRect(
          current.getTransformTo(null),
          Offset.zero & current.size,
        );
        return _encode(box);
      }
      current = current.parent;
    }
    return null;
  }
}
