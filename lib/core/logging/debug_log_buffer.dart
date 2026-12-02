import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:logger/logger.dart';

/// Log severity levels supported by the Admin Debug Log Console.
enum DebugLogLevel { error, warning, info, debug }

/// Single immutable log record stored in [DebugLogBuffer].
@immutable
class DebugLogEntry {
  const new({
    required this.id,
    required this.timestamp,
    required this.level,
    required this.source,
    required this.message,
  });

  final int id;
  final DateTime timestamp;
  final DebugLogLevel level;
  final String source;
  final String message;
}

/// Bounded in-memory ring buffer capturing debug logs strictly in [kDebugMode].
///
/// Entries are never persisted to disk and are evicted FIFO once [maxEntries]
/// is reached so memory usage remains strictly bounded.
class DebugLogBuffer extends ChangeNotifier {
  new({this.maxEntries = 500});

  static final DebugLogBuffer instance = DebugLogBuffer();

  static final RegExp _ansiEscapeRegex = RegExp(r'\x1B\[[0-9;]*[a-zA-Z]');

  final int maxEntries;
  final ListQueue<DebugLogEntry> _entries = ListQueue<DebugLogEntry>();
  int _nextId = 0;
  bool _isRecording = false;
  bool _notifyScheduled = false;

  /// Returns entries ordered newest-first.
  List<DebugLogEntry> get entries =>
      List<DebugLogEntry>.unmodifiable(_entries.toList().reversed);

  int get length => _entries.length;

  int countByLevel(DebugLogLevel level) {
    var count = 0;
    for (final entry in _entries) {
      if (entry.level == level) count++;
    }
    return count;
  }

  /// Computes per-level entry counts in a single pass over the buffer.
  Map<DebugLogLevel, int> levelCounts() {
    var error = 0;
    var warning = 0;
    var info = 0;
    var debug = 0;
    for (final entry in _entries) {
      switch (entry.level) {
        case DebugLogLevel.error:
          error++;
        case DebugLogLevel.warning:
          warning++;
        case DebugLogLevel.info:
          info++;
        case DebugLogLevel.debug:
          debug++;
      }
    }
    return {
      DebugLogLevel.error: error,
      DebugLogLevel.warning: warning,
      DebugLogLevel.info: info,
      DebugLogLevel.debug: debug,
    };
  }

  void _notifySafe() {
    if (!hasListeners) return;
    SchedulerBinding? binding;
    try {
      binding = SchedulerBinding.instance;
    } on Object {
      binding = null;
    }
    if (binding == null) {
      notifyListeners();
      return;
    }
    final phase = binding.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      if (_notifyScheduled) return;
      _notifyScheduled = true;
      binding.addPostFrameCallback((_) {
        _notifyScheduled = false;
        if (hasListeners) notifyListeners();
      });
      return;
    }
    notifyListeners();
  }

  /// Appends a sanitized log entry when running in [kDebugMode].
  void record({
    required DebugLogLevel level,
    required String message,
    String source = 'Logger',
    DateTime? timestamp,
  }) {
    if (!kDebugMode || _isRecording) return;
    final cleaned = stripAnsi(message).trim();
    if (cleaned.isEmpty) return;

    _isRecording = true;
    try {
      _nextId++;
      if (_entries.length >= maxEntries) {
        _entries.removeFirst();
      }
      _entries.addLast(
        DebugLogEntry(
          id: _nextId,
          timestamp: (timestamp ?? DateTime.now()).toUtc(),
          level: level,
          source: source,
          message: cleaned,
        ),
      );
      _notifySafe();
    } finally {
      _isRecording = false;
    }
  }

  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    _notifySafe();
  }

  static String stripAnsi(String input) =>
      input.replaceAll(_ansiEscapeRegex, '');

  static DebugLogLevel mapLoggerLevel(Level level) {
    return switch (level) {
      Level.fatal || Level.error => DebugLogLevel.error,
      Level.warning => DebugLogLevel.warning,
      Level.info => DebugLogLevel.info,
      Level.debug ||
      Level.trace ||
      Level.all ||
      Level.off => DebugLogLevel.debug,
      _ => DebugLogLevel.debug,
    };
  }
}

/// [LogOutput] adapter that mirrors `package:logger` events into
/// [DebugLogBuffer] (active only in [kDebugMode]).
class DebugBufferLogOutput extends LogOutput {
  new(this._buffer);

  final DebugLogBuffer _buffer;

  @override
  void output(OutputEvent event) {
    if (!kDebugMode) return;
    final joined = event.lines.map(DebugLogBuffer.stripAnsi).join('\n').trim();
    if (joined.isEmpty) return;
    _buffer.record(
      level: DebugLogBuffer.mapLoggerLevel(event.level),
      message: joined,
      timestamp: event.origin.time,
    );
  }
}
