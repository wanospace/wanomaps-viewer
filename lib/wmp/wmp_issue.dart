/// Issues and errors produced while reading WMP packages. Pure Dart.
library;

enum WmpSeverity { error, warning, info }

class WmpIssue {
  const WmpIssue(this.severity, this.code, this.message);

  final WmpSeverity severity;

  /// Stable machine-readable code, mirrors the Builder's reference reader (e.g. `manifest.version`).
  final String code;
  final String message;

  bool get isError => severity == WmpSeverity.error;

  @override
  String toString() => '[${severity.name.toUpperCase()}] $message';
}

/// The file cannot be read as a WMP package at all.
class WmpException implements Exception {
  WmpException(this.message);

  final String message;

  @override
  String toString() => 'WmpException: $message';
}
