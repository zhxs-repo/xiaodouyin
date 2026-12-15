import 'dart:developer' as developer;

/// 轻量性能埋点：向 DevTools Timeline 写入事件，需排查时可用
/// `--dart-define=PERF_TRACE=true` 同时在日志中输出耗时。
class PerfTrace {
  static const bool enabled = bool.fromEnvironment('PERF_TRACE');

  static T sync<T>(String name, T Function() body, {Map<String, Object?>? args}) {
    final sw = Stopwatch()..start();
    try {
      return body();
    } finally {
      _emit(name, sw.elapsedMicroseconds, args);
    }
  }

  static Future<T> async<T>(
    String name,
    Future<T> Function() body, {
    Map<String, Object?>? args,
  }) async {
    final sw = Stopwatch()..start();
    try {
      return await body();
    } finally {
      _emit(name, sw.elapsedMicroseconds, args);
    }
  }

  static void mark(String name, {Map<String, Object?>? args}) {
    developer.Timeline.instantSync(name, arguments: args ?? const {});
    if (enabled) {
      developer.log('$name $args', name: 'PERF');
    }
  }

  static void _emit(String name, int micros, Map<String, Object?>? args) {
    final ms = micros / 1000.0;
    developer.Timeline.instantSync(name, arguments: {
      'ms': ms,
      ...?args,
    });
    if (enabled) {
      final text = ms.toStringAsFixed(2);
      developer.log('${text}ms $name $args', name: 'PERF');
    }
  }
}
