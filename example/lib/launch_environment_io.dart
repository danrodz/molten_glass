import 'dart:io' show Platform;

/// The process environment (desktop and Android).
Map<String, String> readProcessEnvironment() => Platform.environment;
