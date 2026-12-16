import 'dart:io';
import 'dart:typed_data';

import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;

import '../../core/utils/path_utils.dart';
import '../../core/utils/platform_utils.dart';

enum ScreenshotSaveLocation { gallery, appFolder }

class ScreenshotSaveResult {
  final bool success;
  final ScreenshotSaveLocation? location;

  /// 保存到应用截图目录时的文件路径；保存到相册时为空。
  final String? path;

  /// 相册保存失败后回退到了应用截图目录。
  final bool galleryFailed;

  final String? error;

  const ScreenshotSaveResult._({
    required this.success,
    this.location,
    this.path,
    this.galleryFailed = false,
    this.error,
  });

  const ScreenshotSaveResult.success(
    ScreenshotSaveLocation location, {
    String? path,
    bool galleryFailed = false,
  }) : this._(
          success: true,
          location: location,
          path: path,
          galleryFailed: galleryFailed,
        );

  const ScreenshotSaveResult.failure(String error)
      : this._(success: false, error: error);
}

typedef GalleryImageSaver = Future<void> Function(
  Uint8List bytes,
  String name,
);
typedef ScreenshotDirProvider = Future<Directory> Function();

/// 截图保存：移动端 / Windows / macOS 优先写入系统相册（gal），
/// 相册不可用或失败时回退到应用目录下的「截图」文件夹。
class ScreenshotService {
  ScreenshotService({
    GalleryImageSaver? gallerySaver,
    ScreenshotDirProvider? screenshotDirProvider,
    bool? gallerySupportedOverride,
  })  : _gallerySaver = gallerySaver,
        _screenshotDirProvider = screenshotDirProvider,
        _gallerySupportedOverride = gallerySupportedOverride;

  final GalleryImageSaver? _gallerySaver;
  final ScreenshotDirProvider? _screenshotDirProvider;
  final bool? _gallerySupportedOverride;

  bool get _gallerySupported {
    final override = _gallerySupportedOverride;
    if (override != null) return override;
    return PlatformUtils.isAndroid ||
        PlatformUtils.isIOS ||
        PlatformUtils.isMacOS ||
        PlatformUtils.isWindows;
  }

  Future<ScreenshotSaveResult> saveJpeg(
    Uint8List bytes, {
    DateTime? now,
  }) async {
    if (bytes.isEmpty) return const ScreenshotSaveResult.failure('截图内容为空');

    final name = 'xiaodouyin_${(now ?? DateTime.now()).millisecondsSinceEpoch}';
    var galleryAttempted = false;
    if (_gallerySupported) {
      galleryAttempted = true;
      try {
        final saver = _gallerySaver ??
            (data, baseName) => Gal.putImageBytes(data, name: baseName);
        await saver(bytes, name);
        return const ScreenshotSaveResult.success(
          ScreenshotSaveLocation.gallery,
        );
      } catch (_) {
        // 相册保存失败不阻断流程，继续回退到应用目录
      }
    }

    try {
      final dir = await (_screenshotDirProvider?.call() ??
          _defaultScreenshotDir());
      if (!await dir.exists()) await dir.create(recursive: true);
      final file = File(p.join(dir.path, '$name.jpg'));
      await file.writeAsBytes(bytes, flush: true);
      return ScreenshotSaveResult.success(
        ScreenshotSaveLocation.appFolder,
        path: file.path,
        galleryFailed: galleryAttempted,
      );
    } catch (e) {
      return ScreenshotSaveResult.failure('保存截图失败：$e');
    }
  }

  Future<Directory> _defaultScreenshotDir() async {
    final baseDir = await PathUtils.getBaseDir();
    return Directory(p.join(baseDir.path, '截图'));
  }
}
