import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiaodouyin/data/services/thumbnail_service.dart';

void main() {
  late Directory cacheDir;

  setUp(() {
    cacheDir = Directory.systemTemp.createTempSync('xiaodouyin_thumb_service_');
  });

  tearDown(() {
    if (cacheDir.existsSync()) cacheDir.deleteSync(recursive: true);
  });

  test('并发请求同一视频只生成一次，命中内存/文件缓存', () async {
    var generatorCalls = 0;
    var dirCalls = 0;
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    final service = ThumbnailService(
      supportedOverride: true,
      cacheDirProvider: () async {
        dirCalls++;
        return cacheDir.path;
      },
      thumbnailGenerator: (path) async {
        generatorCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return bytes;
      },
    );

    final results = await Future.wait(
      List.generate(5, (_) => service.getThumbnail('C:/videos/a.mp4')),
    );
    expect(results.every((r) => r != null && r.length == 4), isTrue);
    expect(generatorCalls, 1);
    expect(dirCalls, 1);

    // 内存缓存命中：不再访问目录、不再生成
    final second = await service.getThumbnail('C:/videos/a.mp4');
    expect(second, isNotNull);
    expect(generatorCalls, 1);
    expect(dirCalls, 1);

    // 新实例同缓存目录：命中文件缓存
    var generatorCalls2 = 0;
    final service2 = ThumbnailService(
      supportedOverride: true,
      cacheDirProvider: () async => cacheDir.path,
      thumbnailGenerator: (path) async {
        generatorCalls2++;
        return bytes;
      },
    );
    final fromFile = await service2.getThumbnail('C:/videos/a.mp4');
    expect(fromFile, isNotNull);
    expect(fromFile!.length, 4);
    expect(generatorCalls2, 0);
  });

  test('generateBatch 控制并发生成数量', () async {
    var active = 0;
    var maxActive = 0;
    var calls = 0;
    final service = ThumbnailService(
      supportedOverride: true,
      cacheDirProvider: () async => cacheDir.path,
      thumbnailGenerator: (path) async {
        calls++;
        active++;
        if (active > maxActive) maxActive = active;
        await Future<void>.delayed(const Duration(milliseconds: 15));
        active--;
        return Uint8List.fromList([9]);
      },
    );

    await service.generateBatch(
      List.generate(12, (i) => 'C:/videos/v$i.mp4'),
    );
    expect(calls, 12);
    expect(maxActive, lessThanOrEqualTo(ThumbnailService.maxConcurrency));
    expect(maxActive, greaterThan(1));
  });
}
