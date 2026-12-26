import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';

/// Keeps unexpected errors in a file on Windows, to be sent for fixing.
void logErrors() {
  final flutter = FlutterError.onError;
  FlutterError.onError = (details) {
    flutter?.call(details);
    _write(details.exception, details.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('$error\n$stack');
    _write(error, stack);
    return true;
  };
}

void _write(Object error, StackTrace? stack) {
  final base = Platform.environment['APPDATA'];
  if (!Platform.isWindows || base == null) return;
  try {
    final file = File('$base\\Flawless\\errors.log');
    file.parent.createSync(recursive: true);
    // Old errors are not worth a large file.
    final large = file.existsSync() && file.lengthSync() > 200000;
    file.writeAsStringSync(
      '${DateTime.now()}  $error\n$stack\n',
      mode: large ? FileMode.write : FileMode.append,
    );
  } on FileSystemException {
    // Logging must never cause another error.
  }
}
