import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';
import '../../core/utils/platform_utils.dart';

/// 播放页共用的窗口全屏逻辑（桌面端记住并恢复进入全屏前的窗口尺寸/位置）。
mixin PlayerFullscreenMixin<T extends StatefulWidget> on State<T> {
  bool playerFullscreen = false;
  Size? _preFullscreenSize;
  Offset? _preFullscreenPosition;

  void onWindowEnterFullScreen() {
    if (mounted && !playerFullscreen) {
      setState(() => playerFullscreen = true);
    }
  }

  void onWindowLeaveFullScreen() {
    if (mounted && playerFullscreen) {
      setState(() => playerFullscreen = false);
      _restoreWindowBounds();
    }
  }

  Future<void> togglePlayerFullscreen() async {
    final newValue = !playerFullscreen;
    setState(() => playerFullscreen = newValue);
    if (!PlatformUtils.isDesktop) return;
    if (newValue) {
      _preFullscreenSize = await windowManager.getSize();
      _preFullscreenPosition = await windowManager.getPosition();
    }
    await windowManager.setFullScreen(newValue);
    if (!newValue) {
      await _restoreWindowBounds();
    }
  }

  Future<void> exitPlayerFullscreen() async {
    if (!playerFullscreen) return;
    setState(() => playerFullscreen = false);
    if (!PlatformUtils.isDesktop) return;
    await windowManager.setFullScreen(false);
    await _restoreWindowBounds();
  }

  Future<void> _restoreWindowBounds() async {
    final size = _preFullscreenSize;
    if (size == null) return;
    await windowManager.setSize(size);
    final position = _preFullscreenPosition;
    if (position != null) {
      await windowManager.setPosition(position);
    }
  }
}
