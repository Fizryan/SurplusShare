import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:surplus_share/core/logging/debug_log_buffer.dart';

class LoggerConfig {
  new _();

  static final Logger logger = Logger(
    filter: ProductionFilter(),
    level: kReleaseMode ? Level.warning : Level.debug,
    output: kDebugMode
        ? MultiOutput([
            ConsoleOutput(),
            DebugBufferLogOutput(DebugLogBuffer.instance),
          ])
        : ConsoleOutput(),
    printer: PrettyPrinter(
      methodCount: 0,
      errorMethodCount: 5,
      lineLength: 0,
      dateTimeFormat: DateTimeFormat.onlyTimeAndSinceStart,
    ),
  );
}
