import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiaodouyin/data/services/screenshot_service.dart';

void main() {
  late Directory tempDir;
  final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('xiaodouyin_screenshot_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('优先保存到系统相册，成功时不再写应用目录', () async {
    Uint8List? savedBytes;
    String? savedName;
    final service = ScreenshotService(
      gallerySupportedOverride: true,
      gallerySaver: (data, name) async {
        savedBytes = data;
        savedName = name;
      },
      screenshotDirProvider: () async => tempDir,
    );

    final result = await service.saveJpeg(
      bytes,
      now: DateTime.fromMillisecondsSinceEpoch(1700000000000),
    );

    expect(result.success, isTrue);
    expect(result.location, ScreenshotSaveLocation.gallery);
    expect(result.galleryFailed, isFalse);
    expect(savedBytes, bytes);
    expect(savedName, 'xiaodouyin_1700000000000');
    expect(tempDir.listSync(), isEmpty);
  });

  test('相册保存失败时回退到应用截图目录', () async {
    final service = ScreenshotService(
      gallerySupportedOverride: true,
      gallerySaver: (data, name) async {
        throw Exception('no permission');
      },
      screenshotDirProvider: () async => tempDir,
    );

    final result = await service.saveJpeg(
      bytes,
      now: DateTime.fromMillisecondsSinceEpoch(1700000000000),
    );

    expect(result.success, isTrue);
    expect(result.location, ScreenshotSaveLocation.appFolder);
    expect(result.galleryFailed, isTrue);
    expect(result.path, isNotNull);
    final file = File(result.path!);
    expect(file.existsSync(), isTrue);
    expect(file.readAsBytesSync(), bytes);
    expect(file.uri.pathSegments.last, 'xiaodouyin_1700000000000.jpg');
  });

  test('平台不支持相册时直接写应用截图目录', () async {
    final service = ScreenshotService(
      gallerySupportedOverride: false,
      gallerySaver: (data, name) async {
        fail('不应调用相册保存');
      },
      screenshotDirProvider: () async => tempDir,
    );

    final result = await service.saveJpeg(bytes);

    expect(result.success, isTrue);
    expect(result.location, ScreenshotSaveLocation.appFolder);
    expect(result.galleryFailed, isFalse);
    expect(tempDir.listSync().whereType<File>().length, 1);
  });

  test('空字节返回失败', () async {
    final service = ScreenshotService(
      gallerySupportedOverride: true,
      screenshotDirProvider: () async => tempDir,
    );
    final result = await service.saveJpeg(Uint8List(0));
    expect(result.success, isFalse);
    expect(result.error, isNotEmpty);
  });
}
