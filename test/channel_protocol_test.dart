import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/platform/glass_channel_protocol.dart';

const String _swiftProtocolPath =
    'ios/molten_glass/Sources/molten_glass/GlassChannelProtocol.swift';

// `enum Name {` … `}` blocks and their `static let member = "value"` lines.
final RegExp _swiftEnum = RegExp(r'enum (\w+) \{([^}]*)\}');
final RegExp _swiftConstant = RegExp(r'static let (\w+) = "([^"]*)"');

// `enum Name: String {` … `}` blocks and their `case member = "value"` lines.
final RegExp _swiftStringEnum = RegExp(r'enum (\w+): String \{([^}]*)\}');
final RegExp _swiftCase = RegExp(r'case (\w+) = "([^"]*)"');
final RegExp _swiftShift = RegExp(r'static let (\w+Shift): Int64 = (\d+)');

String _swiftSource() => File(_swiftProtocolPath).readAsStringSync();

Map<String, Map<String, String>> _readSwiftStringEnums() {
  return <String, Map<String, String>>{
    for (final RegExpMatch block in _swiftStringEnum.allMatches(_swiftSource()))
      block.group(1)!: <String, String>{
        for (final RegExpMatch constant in _swiftCase.allMatches(
          block.group(2)!,
        ))
          constant.group(1)!: constant.group(2)!,
      },
  };
}

Map<String, Map<String, String>> _readSwiftProtocol() {
  final String source = File(_swiftProtocolPath).readAsStringSync();
  return <String, Map<String, String>>{
    for (final RegExpMatch block in _swiftEnum.allMatches(source))
      block.group(1)!: <String, String>{
        for (final RegExpMatch constant in _swiftConstant.allMatches(
          block.group(2)!,
        ))
          constant.group(1)!: constant.group(2)!,
      },
  };
}

void main() {
  // The Dart side's names, keyed by the member name both sides use.
  const Map<String, String> dartMethods = <String, String>{
    'waitForMaterial': GlassChannelMethod.waitForMaterial,
    'update': GlassChannelMethod.update,
    'sample': GlassChannelMethod.sample,
    'pressChanged': GlassChannelMethod.pressChanged,
    'materialTraitChanged': GlassChannelMethod.materialTraitChanged,
    'tap': GlassChannelMethod.tap,
    'isGlassEffectAvailable': GlassChannelMethod.isGlassEffectAvailable,
    'accessibilitySettings': GlassChannelMethod.accessibilitySettings,
    'accessibilityChanged': GlassChannelMethod.accessibilityChanged,
  };
  const Map<String, String> dartKeys = <String, String>{
    'identifier': GlassChannelKey.identifier,
    'x': GlassChannelKey.x,
    'y': GlassChannelKey.y,
    'width': GlassChannelKey.width,
    'height': GlassChannelKey.height,
    'shape': GlassChannelKey.shape,
    'cornerRadius': GlassChannelKey.cornerRadius,
    'style': GlassChannelKey.style,
    'interfaceStyle': GlassChannelKey.interfaceStyle,
    'appearance': GlassChannelKey.appearance,
    'eventMicros': GlassChannelKey.eventMicros,
    'initial': GlassChannelKey.initial,
    'tint': GlassChannelKey.tint,
    'pressLight': GlassChannelKey.pressLight,
    'interactive': GlassChannelKey.interactive,
    'tappable': GlassChannelKey.tappable,
    'clip': GlassChannelKey.clip,
    'containerSpacing': GlassChannelKey.containerSpacing,
    'shapes': GlassChannelKey.shapes,
    'scale': GlassChannelKey.scale,
    'area': GlassChannelKey.area,
    'pixels': GlassChannelKey.pixels,
    'pressed': GlassChannelKey.pressed,
    'reduceTransparency': GlassChannelKey.reduceTransparency,
  };
  const Map<String, String> dartNames = <String, String>{
    'plugin': moltenGlassPluginChannelName,
    'viewType': moltenGlassViewType,
    'viewChannelPrefix': moltenGlassViewChannelPrefix,
  };

  final Map<String, Map<String, String>> swift = _readSwiftProtocol();

  test('the method names match the Swift side', () {
    expect(swift['GlassChannelMethod'], dartMethods);
  });

  test('the argument keys match the Swift side', () {
    expect(swift['GlassChannelKey'], dartKeys);
  });

  test('the channel and view names match the Swift side', () {
    expect(swift['GlassChannelName'], dartNames);
    expect(moltenGlassViewChannelName(7), 'molten_glass/glass_layer_7');
  });

  test('the shape and style values match the Dart enum names', () {
    final Map<String, Map<String, String>> enums = _readSwiftStringEnums();
    expect(enums['GlassChannelShapeKind'], <String, String>{
      for (final GlassShapeKind kind in GlassShapeKind.values)
        kind.name: kind.name,
    });
    expect(enums['GlassChannelStyle'], <String, String>{
      for (final GlassStyle style in GlassStyle.values) style.name: style.name,
    });
    expect(enums['GlassChannelInterfaceStyle'], <String, String>{
      for (final style in GlassChannelInterfaceStyle.values)
        style.name: style.name,
    });
  });

  test("Swift reads colors in Dart's ARGB layout", () {
    final Map<String, int> shifts = <String, int>{
      for (final RegExpMatch shift in _swiftShift.allMatches(_swiftSource()))
        shift.group(1)!: int.parse(shift.group(2)!),
    };
    const Color color = Color(0x80FF4000);
    final int argb = color.toARGB32();
    int channel(final String shift) => (argb >> shifts[shift]!) & 0xFF;
    expect(channel('alphaShift'), 0x80);
    expect(channel('redShift'), 0xFF);
    expect(channel('greenShift'), 0x40);
    expect(channel('blueShift'), 0x00);
  });

  test("Swift builds a view's channel name the way Dart does", () {
    expect(_swiftSource(), contains(r'"\(viewChannelPrefix)\(viewId)"'));
    expect(moltenGlassViewChannelName(7), '$moltenGlassViewChannelPrefix${7}');
  });

  test("Swift's sample answer puts each value under its own key", () {
    final String source = _swiftSource();
    for (final String key in <String>['width', 'height', 'scale']) {
      expect(source, contains('GlassChannelKey.$key: $key,'));
    }
    expect(
      source,
      contains(
        'GlassChannelKey.pixels: FlutterStandardTypedData(bytes: pixels)',
      ),
    );
  });
}
