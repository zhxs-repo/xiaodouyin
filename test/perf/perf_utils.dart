import 'dart:convert';

class PerfSummary {
  final double minMs;
  final double medianMs;
  final double maxMs;
  final double meanMs;

  const PerfSummary({
    required this.minMs,
    required this.medianMs,
    required this.maxMs,
    required this.meanMs,
  });

  Map<String, Object?> toJson() => {
        'min_ms': _round(minMs),
        'median_ms': _round(medianMs),
        'max_ms': _round(maxMs),
        'mean_ms': _round(meanMs),
      };

  static double _round(double v) => double.parse(v.toStringAsFixed(2));
}

PerfSummary summarizeMicros(List<int> samplesMicros) {
  final sorted = [...samplesMicros]..sort();
  final n = sorted.length;
  final minMs = sorted.first / 1000.0;
  final maxMs = sorted.last / 1000.0;
  final medianMs = (n.isOdd
          ? sorted[n ~/ 2]
          : (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) / 2) /
      1000.0;
  final meanMs = sorted.fold<int>(0, (sum, e) => sum + e) / n / 1000.0;
  return PerfSummary(
    minMs: minMs,
    medianMs: medianMs,
    maxMs: maxMs,
    meanMs: meanMs,
  );
}

/// 输出稳定可解析的一行：`[PERF] {"scenario":"...", ...}`
void logPerf(String scenario, Map<String, Object?> fields) {
  final payload = <String, Object?>{'scenario': scenario, ...fields};
  // ignore: avoid_print
  print('[PERF] ${jsonEncode(payload)}');
}

double percentileMs(List<int> samplesMicros, double percentile) {
  if (samplesMicros.isEmpty) return 0;
  final sorted = [...samplesMicros]..sort();
  final index = ((sorted.length - 1) * percentile).round();
  return sorted[index] / 1000.0;
}
