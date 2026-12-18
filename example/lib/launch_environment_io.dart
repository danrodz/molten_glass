import 'dart:io' show Platform;

/// The process environment (desktop).
Map<String, String> readProcessEnvironment() => Platform.environment;
