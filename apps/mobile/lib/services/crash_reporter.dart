import 'package:flutter/foundation.dart';

/// Opt-in error reports. Only the error's type and our own code locations are sent, never its message,
/// because messages can contain video titles or names.
class CrashReporter {
  CrashReporter._();

  static Future<void> Function(Map<String, dynamic> report)? _send;

  static void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      previous?.call(details);
      report(details.exception, details.stack);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      report(error, stack);
      return false;
    };
  }

  /// Passing null switches reporting off.
  static void setSender(Future<void> Function(Map<String, dynamic> report)? send) => _send = send;

  static void report(Object error, StackTrace? stack) {
    _send?.call(buildReport(error, stack)).catchError((_) {});
  }

  @visibleForTesting
  static Map<String, dynamic> buildReport(Object error, StackTrace? stack) => {
        'type': error.runtimeType.toString(),
        'platform': defaultTargetPlatform.name,
        'frames': [
          for (final line in (stack ?? StackTrace.empty).toString().split('\n'))
            if (line.contains('package:safe_tube/')) line.trim(),
        ].take(15).toList(),
      };
}
