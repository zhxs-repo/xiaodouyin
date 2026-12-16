import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:video_thumbnail/video_thumbnail.dart';
import '../../core/utils/device_performance.dart';
import '../../core/utils/path_utils.dart';

typedef ThumbnailGenerator = Future<Uint8List?> Function(String videoPath);

class ThumbnailService {
  ThumbnailService({
    bool? supportedOverride,
    Future<String> Function()? cacheDirProvider,
    ThumbnailGenerator? thumbnailGenerator,
  })  : _supportedOverride = supportedOverride,
        _cacheDirProvider = cacheDirProvider,
        _thumbnailGenerator = thumbnailGenerator;

  static const int maxConcurrency = 5;
  // video_thumbnail 只提供 android/ios 实现，桌面端调用必抛 MissingPluginException
  static bool get isSupported =>
      Platform.isAndroid || Platform.isIOS;

  final bool? _supportedOverride;
  final Future<String> Function()? _cacheDirProvider;
  final ThumbnailGenerator? _thumbnailGenerator;

  bool get _supported => _supportedOverride ?? isSupported;

  // LinkedHashMap 按插入顺序迭代；命中时删后重插即为真正 LRU
  final LinkedHashMap<String, Uint8List> _memoryCache = LinkedHashMap();
  static const int maxMemoryCacheSize = 100 * 1024 * 1024; // 高端档位上限
  int get _memoryCacheLimit => DevicePerformance.profile
      .thumbnailMemoryCacheBytes
      .clamp(1, maxMemoryCacheSize)
      .toInt();
  int _currentCacheSize = 0;

  Future<String>? _cacheDirFuture;
  final Map<String, Future<Uint8List?>> _inFlight = {};

  Future<String> _getCacheDir() =>
      _cacheDirFuture ??=
          (_cacheDirProvider?.call() ?? PathUtils.getVideoThumbCacheDir());

  Future<Uint8List?> getThumbnail(String videoPath) {
    if (!_supported) return Future.value(null);
    final safeName = PathUtils.getSafeThumbnailName(videoPath);

    // 1. 内存缓存（命中后移到末尾，维持 LRU 顺序）
    final cached = _memoryCache.remove(safeName);
    if (cached != null) {
      _memoryCache[safeName] = cached;
      return Future.value(cached);
    }

    // 同一视频在途请求复用同一个 Future，避免重建/滚动时重复生成
    final existing = _inFlight[safeName];
    if (existing != null) return existing;

    final future = _loadOrGenerate(videoPath, safeName);
    _inFlight[safeName] = future;
    return future.whenComplete(() {
      if (identical(_inFlight[safeName], future)) {
        _inFlight.remove(safeName);
      }
    });
  }

  Future<Uint8List?> _loadOrGenerate(String videoPath, String safeName) async {
    // 2. 文件缓存
    final cacheDir = await _getCacheDir();
    final cacheFile = File('$cacheDir/$safeName');
    if (await cacheFile.exists()) {
      try {
        final bytes = await cacheFile.readAsBytes();
        _addToMemoryCache(safeName, bytes);
        return bytes;
      } catch (_) {
        // 文件读取失败时回退到重新生成
      }
    }

    // 3. 生成
    return _generateAndCache(videoPath, safeName, cacheDir);
  }

  Future<void> generateBatch(List<String> videoPaths) async {
    if (!_supported) return;
    final concurrency = DevicePerformance.profile.thumbnailConcurrency
        .clamp(1, maxConcurrency)
        .toInt();
    for (var i = 0; i < videoPaths.length; i += concurrency) {
      final end = (i + concurrency).clamp(0, videoPaths.length);
      final batch = videoPaths.sublist(i, end);
      await Future.wait(batch.map(getThumbnail));
    }
  }

  Future<void> cleanInvalid(List<String> validVideoPaths) async {
    final cacheDir = await _getCacheDir();
    final dir = Directory(cacheDir);
    if (!await dir.exists()) return;

    final validNames = validVideoPaths.map(PathUtils.getSafeThumbnailName).toSet();

    await for (final entity in dir.list()) {
      if (entity is File) {
        final name = p.basename(entity.path);
        if (!validNames.contains(name)) {
          await entity.delete();
        }
      }
    }
  }

  Future<Uint8List?> _generateAndCache(String videoPath, String safeName, String cacheDir) async {
    try {
      final generator = _thumbnailGenerator;
      final bytes = generator != null
          ? await generator(videoPath)
          : await VideoThumbnail.thumbnailData(
              video: videoPath,
              imageFormat: ImageFormat.JPEG,
              maxWidth: 200,
              quality: 75,
            );

      if (bytes != null) {
        final cacheFile = File('$cacheDir/$safeName');
        try {
          await cacheFile.writeAsBytes(bytes);
        } catch (_) {}
        _addToMemoryCache(safeName, bytes);
      }

      return bytes;
    } catch (_) {
      return null;
    }
  }

  void _addToMemoryCache(String key, Uint8List bytes) {
    final existing = _memoryCache.remove(key);
    if (existing != null) _currentCacheSize -= existing.length;
    // LRU淘汰：超限时移除最旧条目直到有足够空间
    while (_currentCacheSize + bytes.length > _memoryCacheLimit && _memoryCache.isNotEmpty) {
      final oldestKey = _memoryCache.keys.first;
      final removed = _memoryCache.remove(oldestKey);
      if (removed != null) _currentCacheSize -= removed.length;
    }
    _memoryCache[key] = bytes;
    _currentCacheSize += bytes.length;
  }
}
