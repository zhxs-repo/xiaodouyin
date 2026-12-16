import 'package:flutter_test/flutter_test.dart';
import 'package:xiaodouyin/core/utils/device_performance.dart';
import 'package:xiaodouyin/data/models/app_config.dart';

void main() {
  tearDown(DevicePerformance.debugReset);

  group('DevicePerformance.classify', () {
    test('低内存移动设备判定为低端', () {
      expect(
        DevicePerformance.classify(cores: 8, memoryMb: 2800),
        PerformanceTier.low,
      );
      expect(
        DevicePerformance.classify(cores: 4, memoryMb: 2048),
        PerformanceTier.low,
      );
    });

    test('中等内存或四核设备判定为中端', () {
      expect(
        DevicePerformance.classify(cores: 8, memoryMb: 4096),
        PerformanceTier.medium,
      );
      expect(
        DevicePerformance.classify(cores: 4, memoryMb: 8192),
        PerformanceTier.medium,
      );
      expect(
        DevicePerformance.classify(cores: 4, memoryMb: 3072),
        PerformanceTier.medium,
      );
    });

    test('高内存多核移动设备判定为高端', () {
      expect(
        DevicePerformance.classify(cores: 8, memoryMb: 8192),
        PerformanceTier.high,
      );
    });

    test('桌面端始终按高端处理', () {
      expect(
        DevicePerformance.classify(cores: 2, memoryMb: 2048, mobile: false),
        PerformanceTier.high,
      );
    });

    test('读不到内存时按核心数分档', () {
      expect(
        DevicePerformance.classify(cores: 4, memoryMb: null),
        PerformanceTier.medium,
      );
      expect(
        DevicePerformance.classify(cores: 8, memoryMb: null),
        PerformanceTier.high,
      );
    });
  });

  group('DevicePerformance setting', () {
    test('auto 使用检测档位，手动模式覆盖检测档位', () {
      DevicePerformance.debugConfigure(
        detected: PerformanceTier.low,
        setting: 'auto',
      );
      expect(DevicePerformance.effective, PerformanceTier.low);
      expect(DevicePerformance.profile.blurEnabled, isFalse);
      expect(DevicePerformance.profile.playerCacheSize, 2);

      DevicePerformance.applySetting('high');
      expect(DevicePerformance.effective, PerformanceTier.high);
      expect(DevicePerformance.profile.blurEnabled, isTrue);
      expect(DevicePerformance.profile.playerCacheSize, 3);

      DevicePerformance.applySetting('medium');
      expect(DevicePerformance.effective, PerformanceTier.medium);
      expect(DevicePerformance.profile.thumbnailConcurrency, 3);

      DevicePerformance.applySetting('low');
      expect(DevicePerformance.effective, PerformanceTier.low);
      expect(DevicePerformance.profile.progressThumbnailsEnabled, isFalse);

      DevicePerformance.applySetting('auto');
      expect(DevicePerformance.effective, PerformanceTier.low);
    });
  });

  test('AppConfig 持久化 performanceMode，默认 auto', () {
    const defaults = AppConfig();
    expect(defaults.performanceMode, 'auto');

    final json = defaults.copyWith(performanceMode: 'low').toJson();
    expect(json['performanceMode'], 'low');

    final restored = AppConfig.fromJson(json);
    expect(restored.performanceMode, 'low');
  });
}
