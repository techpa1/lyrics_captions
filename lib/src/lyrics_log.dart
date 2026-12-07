import 'package:flutter/foundation.dart';

/// Package logger. Hosts can ignore this; messages go to the debug console.
final LyricsLogger logger = LyricsLogger();

class LyricsLogger {
  void info(Object message) {
    debugPrint('$message');
  }

  void warning(Object message) {
    debugPrint('$message');
  }
}
