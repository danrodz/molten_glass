import 'dart:io' show Platform;

/// The host operating system version string, for example
/// `Version 26.0 (Build 23A341)` on iOS.
String? readOperatingSystemVersion() => Platform.operatingSystemVersion;
