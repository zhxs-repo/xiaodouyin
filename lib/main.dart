import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:window_manager/window_manager.dart';
import 'core/utils/platform_utils.dart';
import 'core/utils/device_performance.dart';
import 'data/services/storage_service.dart';
import 'app.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 先按自动检测档位设置 Flutter 图片缓存上限；读取用户配置后会再次按实际档位应用
  await DevicePerformance.detect();
  PaintingBinding.instance.imageCache.maximumSizeBytes =
      DevicePerformance.profile.imageCacheMaxBytes;
  MediaKit.ensureInitialized();
  if (PlatformUtils.isDesktop) {
    await windowManager.ensureInitialized();
  }
  // 预初始化StorageService
  final storage = await StorageService.getInstance();
  runApp(App(storage: storage));
  // 权限申请不阻塞首帧：首帧渲染完成后再弹出系统权限流程
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_requestPermissions());
  });
}

Future<void> _requestPermissions() async {
  if (!PlatformUtils.isMobile) return;
  // Android 13+ 细分媒体权限
  await [
    Permission.videos,
    Permission.photos,
    Permission.audio,
  ].request();
  // Android 12 及以下需要整体存储权限
  await Permission.storage.request();
  // 选择文件夹/导入文件需要MANAGE_EXTERNAL_STORAGE
  await Permission.manageExternalStorage.request();
}
