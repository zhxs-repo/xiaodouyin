import 'dart:async';
import 'package:flutter/material.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:media_kit/media_kit.dart';
import '../../core/theme/app_theme.dart';

/// 移动端播放手势: 左上 1/3 区域竖向拖动 → 音量 / 右上 1/3 区域竖向拖动 → 系统亮度
/// 其余区域不注册竖向拖动，保证上下滑动切视频能穿透到 PageView
/// 桌面端不启用 (走 MouseRegion 唤出 UI 流程)
class PlaybackGestureDetector extends StatefulWidget {
  final Widget child;
  final Player? player;
  final ValueChanged<double>? onVolumeChanged; // 0-100
  final VoidCallback? onSingleTap;
  final VoidCallback? onDoubleTap;
  final ValueChanged<DragEndDetails>? onHorizontalDragEnd;

  const PlaybackGestureDetector({
    super.key,
    required this.child,
    this.player,
    this.onVolumeChanged,
    this.onSingleTap,
    this.onDoubleTap,
    this.onHorizontalDragEnd,
  });

  @override
  State<PlaybackGestureDetector> createState() => _PlaybackGestureDetectorState();
}

enum _GestureType { none, brightness, volume }

class _PlaybackGestureDetectorState extends State<PlaybackGestureDetector>
    with WidgetsBindingObserver {
  _GestureType _activeGesture = _GestureType.none;
  double _currentValue = 0; // 0-1 范围
  bool _showOverlay = false;
  Timer? _hideTimer;
  // 本次拖动是否已产生位移: 亮度起点异步读取时,有位移后不再覆盖当前值
  bool _hasDragged = false;

  // 防止对 player 的频繁 setVolume
  int _lastVolumeApplied = 0;

  // 用户上次设置的亮度 (用于屏幕旋转后重设)
  double? _userSetBrightness;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    // 离开播放页时把亮度交还系统，否则手势设定的亮度会一直残留在全 App
    if (_userSetBrightness != null) {
      _userSetBrightness = null;
      unawaited(ScreenBrightness().resetScreenBrightness());
    }
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    // 屏幕方向/尺寸变化后,重新应用用户设置的亮度
    if (_userSetBrightness != null) {
      ScreenBrightness().setScreenBrightness(_userSetBrightness!);
    }
  }

  void _startOverlay() {
    _hideTimer?.cancel();
    if (!_showOverlay) setState(() => _showOverlay = true);
    _hideTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _showOverlay = false);
    });
  }

  void _onVerticalDragStart(_GestureType type) {
    _activeGesture = type;
    _hasDragged = false;

    if (type == _GestureType.brightness) {
      // 先用上次设定值兜底,保证异步读取返回前的位移也能正确累加
      _currentValue = _userSetBrightness ?? 0.5;
      ScreenBrightness()
          .current
          .then((v) {
            if (!mounted || _hasDragged || _activeGesture != type) return;
            setState(() => _currentValue = v.clamp(0.0, 1.0));
          })
          // 读取失败时保留兜底起点
          .catchError((_) {});
      setState(() => _showOverlay = true);
    } else {
      final current = widget.player?.state.volume ?? 0.0;
      _currentValue = (current / 100.0).clamp(0.0, 1.0);
      _lastVolumeApplied = current.round();
      setState(() => _showOverlay = true);
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails details, Size size) {
    if (_activeGesture == _GestureType.none) return;
    _hasDragged = true;
    // 屏幕高度的 1/3 拖动对应 0→1 的完整变化量
    final sensitivity = 3.0 / size.height;
    final delta = -details.primaryDelta! * sensitivity;
    final newValue = (_currentValue + delta).clamp(0.0, 1.0);
    if ((newValue - _currentValue).abs() < 0.001) return;
    _currentValue = newValue;
    setState(() {});

    if (_activeGesture == _GestureType.brightness) {
      _userSetBrightness = _currentValue;
      ScreenBrightness().setScreenBrightness(_currentValue);
    } else if (_activeGesture == _GestureType.volume) {
      final newVol = (_currentValue * 100).round();
      if (newVol != _lastVolumeApplied) {
        _lastVolumeApplied = newVol;
        widget.player?.setVolume(newVol.toDouble());
        widget.onVolumeChanged?.call(newVol.toDouble());
      }
    }
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (_activeGesture == _GestureType.brightness) {
      _userSetBrightness = _currentValue;
      ScreenBrightness().setScreenBrightness(_currentValue);
    }
    _activeGesture = _GestureType.none;
    _startOverlay();
  }

  Widget _buildVerticalZone(_GestureType type, Size size) {
    final zoneWidth = size.width / 2;
    final zoneHeight = size.height / 3;
    return Positioned(
      top: 0,
      left: type == _GestureType.volume ? 0 : null,
      right: type == _GestureType.volume ? null : 0,
      width: zoneWidth,
      height: zoneHeight,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: (_) => _onVerticalDragStart(type),
        onVerticalDragUpdate: (d) => _onVerticalDragUpdate(d, size),
        onVerticalDragEnd: _onVerticalDragEnd,
      ),
    );
  }

  void _onDoubleTap() {
    widget.onDoubleTap?.call();
  }

  void _onSingleTap() {
    widget.onSingleTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return Stack(
          children: [
            // 全屏点击/横滑层：不注册竖向拖动，其余区域的上滑可穿透给 PageView 切视频
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _onSingleTap,
                onDoubleTap: _onDoubleTap,
                onHorizontalDragEnd: widget.onHorizontalDragEnd,
              ),
            ),
            // 左上音量 / 右上亮度
            _buildVerticalZone(_GestureType.volume, size),
            _buildVerticalZone(_GestureType.brightness, size),
            // 内容
            widget.child,
            // 浮层
            if (_showOverlay && _activeGesture != _GestureType.none)
              Center(child: _buildOverlay()),
          ],
        );
      },
    );
  }

  Widget _buildOverlay() {
    final isBrightness = _activeGesture == _GestureType.brightness;
    final icon = isBrightness
        ? (_currentValue < 0.33
            ? Icons.brightness_low_rounded
            : (_currentValue < 0.66 ? Icons.brightness_medium_rounded : Icons.brightness_high_rounded))
        : (_currentValue <= 0
            ? Icons.volume_off_rounded
            : (_currentValue < 0.33
                ? Icons.volume_mute_rounded
                : (_currentValue < 0.66 ? Icons.volume_down_rounded : Icons.volume_up_rounded)));
    final percent = (_currentValue * 100).round();
    return GlassContainer(
      decoration: GlassDecoration.strong.copyWith(
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 36),
          const SizedBox(height: 8),
          Text(
            isBrightness ? '亮度' : '音量',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            '$percent%',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: 120,
            child: LinearProgressIndicator(
              value: _currentValue,
              backgroundColor: Colors.white24,
              valueColor: AlwaysStoppedAnimation<Color>(Theme.of(context).colorScheme.primary),
            ),
          ),
        ],
      ),
    );
  }
}
