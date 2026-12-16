import 'dart:io';

import 'package:flutter/foundation.dart';

import 'platform_utils.dart';

/// 设备性能档位，用于在低端设备上自动收敛重特效与缓存占用。
enum PerformanceTier { low, medium, high }

extension PerformanceTierLabel on PerformanceTier {
  String get label => switch (this) {
        PerformanceTier.low => '低端',
        PerformanceTier.medium => '中端',
        PerformanceTier.high => '高端',
      };
}

/// 某个性能档位下实际生效的降级策略。
@immutable
class PerformanceProfile {
  final PerformanceTier tier;
  final bool blurEnabled;
  final bool progressThumbnailsEnabled;
  final int playerCacheSize;
  final int thumbnailConcurrency;
  final int thumbnailMemoryCacheBytes;
  final int imageCacheMaxBytes;

  const PerformanceProfile({
    required this.tier,
    required this.blurEnabled,
    required this.progressThumbnailsEnabled,
    required this.playerCacheSize,
    required this.thumbnailConcurrency,
    required this.thumbnailMemoryCacheBytes,
    required this.imageCacheMaxBytes,
  });

  factory PerformanceProfile.of(PerformanceTier tier) => switch (tier) {
        PerformanceTier.low => const PerformanceProfile(
            tier: PerformanceTier.low,
            blurEnabled: false,
            progressThumbnailsEnabled: false,
            playerCacheSize: 2,
            thumbnailConcurrency: 2,
            thumbnailMemoryCacheBytes: 32 * 1024 * 1024,
            imageCacheMaxBytes: 16 * 1024 * 1024,
          ),
        PerformanceTier.medium => const PerformanceProfile(
            tier: PerformanceTier.medium,
            blurEnabled: true,
            progressThumbnailsEnabled: true,
            playerCacheSize: 3,
            thumbnailConcurrency: 3,
            thumbnailMemoryCacheBytes: 64 * 1024 * 1024,
            imageCacheMaxBytes: 24 * 1024 * 1024,
          ),
        PerformanceTier.high => const PerformanceProfile(
            tier: PerformanceTier.high,
            blurEnabled: true,
            progressThumbnailsEnabled: true,
            playerCacheSize: 3,
            thumbnailConcurrency: 5,
            thumbnailMemoryCacheBytes: 100 * 1024 * 1024,
            imageCacheMaxBytes: 30 * 1024 * 1024,
          ),
      };
}

/// 设备性能检测与全局生效档位。
///
/// 配置里的 performanceMode 可以是 auto / low / medium / high：
/// auto 使用启动时检测到的档位，手动指定则覆盖自动检测。
class DevicePerformance {
  DevicePerformance._();

  static PerformanceTier _detected = PerformanceTier.high;
  static PerformanceTier _effective = PerformanceTier.high;
  static String _setting = 'auto';
  static bool _hasDetected = false;

  /// 自动检测到的设备档位。
  static PerformanceTier get detected => _detected;

  /// 当前实际生效的档位（考虑用户手动设置）。
  static PerformanceTier get effective => _effective;

  static PerformanceProfile get profile => PerformanceProfile.of(_effective);

  /// 检测设备性能档位；同一进程内默认只检测一次。
  static Future<PerformanceTier> detect({bool force = false}) async {
    if (_hasDetected && !force) return _detected;
    final memoryMb = await _readTotalMemoryMb();
    _detected = classify(
      cores: Platform.numberOfProcessors,
      memoryMb: memoryMb,
      mobile: PlatformUtils.isMobile,
    );
    _hasDetected = true;
    _effective = resolve(_setting, _detected);
    return _detected;
  }

  /// 应用配置里的性能模式。
  static void applySetting(String setting) {
    _setting = setting;
    _effective = resolve(setting, _detected);
  }

  static PerformanceTier resolve(String setting, PerformanceTier detected) {
    return switch (setting) {
      'low' => PerformanceTier.low,
      'medium' => PerformanceTier.medium,
      'high' => PerformanceTier.high,
      _ => detected,
    };
  }

  /// 桌面端默认按高端处理；移动端结合 CPU 核心数与总内存分档。
  /// 安卓 /proc/meminfo 的 MemTotal 会略小于标称内存，阈值留了余量。
  static PerformanceTier classify({
    int? cores,
    int? memoryMb,
    bool mobile = true,
  }) {
    if (!mobile) return PerformanceTier.high;
    final cpu = cores ?? 8;
    if (memoryMb == null) {
      return cpu <= 4 ? PerformanceTier.medium : PerformanceTier.high;
    }
    if (memoryMb < 3072) return PerformanceTier.low;
    if (memoryMb < 6144 || cpu <= 4) return PerformanceTier.medium;
    return PerformanceTier.high;
  }

  static Future<int?> _readTotalMemoryMb() async {
    if (!Platform.isAndroid && !Platform.isLinux) return null;
    try {
      final memInfo = await File('/proc/meminfo').readAsString();
      final match = RegExp(r'MemTotal:\s+(\d+)\s+kB').firstMatch(memInfo);
      if (match != null) {
        return int.parse(match.group(1)!) ~/ 1024;
      }
    } catch (_) {
      // 读不到内存信息时退回按核心数分档
    }
    return null;
  }

  @visibleForTesting
  static void debugConfigure({
    PerformanceTier detected = PerformanceTier.high,
    String setting = 'auto',
  }) {
    _detected = detected;
    _setting = setting;
    _effective = resolve(setting, detected);
    _hasDetected = true;
  }

  @visibleForTesting
  static void debugReset() {
    _detected = PerformanceTier.high;
    _effective = PerformanceTier.high;
    _setting = 'auto';
    _hasDetected = false;
  }
}
