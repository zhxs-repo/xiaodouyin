import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:provider/provider.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:preload_page_view/preload_page_view.dart';
import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';
import '../../core/utils/device_performance.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/text_effects.dart';
import '../gestures/desktop_shortcuts.dart';
import '../../providers/video_player_provider.dart';
import '../../providers/config_provider.dart';
import '../../providers/favorite_provider.dart';
import '../../providers/danmaku_provider.dart';
import '../../providers/timer_provider.dart';
import '../../providers/resume_provider.dart';
import '../../providers/device_provider.dart';
import '../../data/repositories/video_repository.dart';
import '../../data/services/danmaku_xml_parser.dart';
import '../../data/services/subtitle_service.dart';
import '../player/fullscreen_mixin.dart';
import '../player/player_danmaku.dart';
import '../player/player_pool.dart';
import '../player/player_widgets.dart';
import '../../data/services/file_service.dart';
import '../../data/services/screenshot_service.dart';
import '../../data/models/video_item.dart';
import '../../data/models/app_config.dart';
import '../../core/utils/toast_util.dart';
import '../../core/utils/route_observer.dart';
import '../widgets/danmaku_overlay.dart';
import '../widgets/favorite_button.dart';
import '../widgets/real_time_counter.dart';
import '../widgets/timer_display.dart';
import '../widgets/modern_progress_bar.dart';
import '../widgets/app_dialogs.dart';
import '../widgets/playback_gesture_detector.dart';
import 'video_list_page.dart';
import 'notebook_page.dart';
import 'settings_page.dart';
import 'video_settings_page.dart';

class VideoPlayerPage extends StatefulWidget {
  const VideoPlayerPage({super.key});

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage>
    with WidgetsBindingObserver, WindowListener, PlayerFullscreenMixin, RouteAware
    implements PlayerShortcutHandler {
  // --- LRU 播放器池（以视频路径为 key，列表变更/切模式后不会错位复用）---
  late final PlayerPool<String> _players;
  final ScreenshotService _screenshotService = ScreenshotService();
  bool _isCapturingScreenshot = false;

  // --- 控制器 ---
  final PreloadPageController _pageController = PreloadPageController();

  // --- 状态 ---
  int _currentPageIndex = 0;
  bool _isPlaying = true;
  bool _isAppActive = true;
  int _rotationState = 0; // 0=正常, 1=横屏1.8x, 2=横屏2.24x
  StreamSubscription<bool>? _playingSubscription;
  StreamSubscription<bool>? _completedSubscription;
  StreamSubscription<Duration>? _danmakuPositionSub;
  late final ResumeProvider _resumeProvider;
  late final DanmakuProvider _danmaku;
  // 当前已加载弹幕对应的视频路径与在途加载序号（快速滑动时丢弃过期结果）
  String? _danmakuVideoPath;
  int _danmakuSeq = 0;

  // --- 路由挂起 (被上层页面覆盖时释放播放器,重新露出时按记忆位置重建) ---
  Route? _observedRoute;
  bool _isSuspended = false;
  String? _suspendedPath;
  Duration? _suspendedPosition;
  bool _suspendedWasPlaying = false;
  Timer? _suspendTimer;

  // --- 双击红心动画 ---
  final List<_LikeAnimation> _likeAnimations = [];
  int _likeAnimationIdCounter = 0;

  // --- UI自动隐藏 ---
  bool _isUiVisible = true;
  Timer? _uiHideTimer;
  bool _isMenuOpen = false; // PopupMenu 打开期间暂停 UI 自动隐藏
  // 鼠标位置 (用于桌面端检测)
  Offset? _lastMousePos;

  // --- 音量 (桌面端) ---
  double _volume = 100;
  double _lastNonZeroVolume = 100;

  @override
  void initState() {
    super.initState();
    _players = PlayerPool<String>(
      maxCacheSize: DevicePerformance.profile.playerCacheSize,
      mediaOf: (path) => path,
      onEntryCreated: (path, entry) => _loadSubtitles(entry.player, path),
      onErrorChanged: (_, _) {
        if (mounted) setState(() {});
      },
    );
    _resumeProvider = context.read<ResumeProvider>();
    _danmaku = context.read<DanmakuProvider>();
    WidgetsBinding.instance.addObserver(this);
    if (PlatformUtils.isDesktop) {
      windowManager.addListener(this);
    }
    _loadVideos();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute && route != _observedRoute) {
      appRouteObserver.unsubscribe(this);
      appRouteObserver.subscribe(this, route);
      _observedRoute = route;
    }
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    _suspendTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (PlatformUtils.isDesktop) {
      windowManager.removeListener(this);
    }
    _playingSubscription?.cancel();
    _completedSubscription?.cancel();
    _danmakuPositionSub?.cancel();
    _danmaku.clearTimeline();
    _uiHideTimer?.cancel();
    _pageController.dispose();
    _players.disposeAll();
    _resumeProvider.stopAutoSave();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasActive = _isAppActive;
    _isAppActive = state == AppLifecycleState.resumed;

    if (!_isAppActive && wasActive) {
      _players.pauseAll();
    } else if (_isAppActive && !wasActive) {
      final path = _currentPath;
      if (path != null) _playPlayer(path);
    }
  }

  // ==================== 路由挂起 ====================

  /// 被上层页面（视频列表、设置等）完全覆盖：等转场动画结束再释放全部播放器，
  /// 否则本页在滑出过程中会先变成黑屏。
  @override
  void didPushNext() {
    _suspendTimer?.cancel();
    _suspendTimer = Timer(const Duration(milliseconds: 400), _suspendPlayback);
  }

  /// 上层页面 pop 回来：重建当前页播放器并恢复到挂起前的位置
  @override
  void didPopNext() {
    _suspendTimer?.cancel();
    _suspendTimer = null;
    _resumePlayback();
  }

  void _suspendPlayback() {
    if (_isSuspended) return;
    final path = _currentPath;
    if (path == null) return;

    final entry = _players[path];
    _suspendedPath = path;
    _suspendedPosition = entry?.player.state.position;
    _suspendedWasPlaying = _isPlaying;
    _isSuspended = true;

    _playingSubscription?.cancel();
    _completedSubscription?.cancel();
    _danmakuPositionSub?.cancel();
    _uiHideTimer?.cancel();
    _resumeProvider.stopAutoSave();
    _players.pauseAll();
    _players.disposeAll();
    if (mounted) {
      setState(() => _isPlaying = false);
    }
  }

  Future<void> _resumePlayback() async {
    if (!_isSuspended) return;
    final path = _suspendedPath;
    final position = _suspendedPosition;
    final wasPlaying = _suspendedWasPlaying;
    _isSuspended = false;
    _suspendedPath = null;
    _suspendedPosition = null;
    _suspendedWasPlaying = false;

    if (path == null) {
      if (mounted) setState(() {});
      return;
    }

    await _players.manageWindow(_currentPageIndex, context.read<VideoPlayerProvider>().displayPathList);
    if (!mounted) return;
    _playPlayer(path);
    final entry = _players[path];
    if (entry == null) return;
    if (!wasPlaying) entry.player.pause();

    if (position != null && position > Duration.zero) {
      // 与首屏续播一致：等播放器真正开始播放后再跳转，否则 seek 会被 open 覆盖
      entry.player.stream.playing
          .firstWhere((p) => p)
          .timeout(const Duration(seconds: 5), onTimeout: () => false)
          .then((playing) {
        if (mounted && playing) entry.player.seek(position);
      });
    }

    _resumeProvider.startAutoSave(
      path,
      () => entry.player.state.position,
      () => entry.player.state.duration,
    );
    _resetUiHideTimer();
    if (mounted) setState(() {});
  }

  // ==================== 视频加载 ====================

  Future<void> _loadVideos() async {
    if (!mounted) return;
    final config = context.read<ConfigProvider>().config;
    final fileService = FileService(customVideoDir: config.customVideoDir);
    final videoRepo = VideoRepository(fileService);
    final videos = await videoRepo.loadVideos();
    if (!mounted) return;
    final provider = context.read<VideoPlayerProvider>();
    if (videos.isNotEmpty) {
      provider.setVideoList(videos);
      // 初始化第一个视频的播放器
      await _initAndPlayVideo(videos[0].path);
    } else {
      // 确保清空空列表状态
      provider.setVideoList([]);
    }
  }

  // ==================== 播放器管理 ====================

  /// 当前页对应的视频路径（列表变更后自动跟随，不再依赖过期的 index）
  String? get _currentPath {
    final pathList = context.read<VideoPlayerProvider>().displayPathList;
    if (_currentPageIndex < 0 || _currentPageIndex >= pathList.length) return null;
    return pathList[_currentPageIndex];
  }

  PlayerCacheEntry? get _currentEntry {
    final path = _currentPath;
    return path == null ? null : _players[path];
  }

  /// 加载字幕：同目录同名字幕优先，其次内封默认字幕轨。
  Future<void> _loadSubtitles(Player player, String videoPath) =>
      SubtitleService.loadForLocalVideo(
        player,
        videoPath,
        isActive: () => mounted,
      );

  /// 自动加载与视频同名的 .xml 弹幕，没有则卸载上一首的弹幕
  Future<void> _loadDanmakuFor(String videoPath) async {
    if (_danmakuVideoPath == videoPath) return;
    _danmakuVideoPath = videoPath;
    final seq = ++_danmakuSeq;
    final danmakus = await DanmakuXmlParser.loadForVideo(videoPath);
    if (!mounted || seq != _danmakuSeq) return;
    if (danmakus.isEmpty) {
      _danmaku.clearTimeline();
    } else {
      _danmaku.loadTimeline(
        danmakus,
        sourcePath: DanmakuXmlParser.xmlPathFor(videoPath),
      );
    }
  }

  Future<void> _pickDanmakuFile() => pickAndLoadDanmakuFile(
    context,
    _danmaku,
    onBeforeLoad: () => _danmakuSeq++,
  );

  void _playPlayer(String path) {
    final entry = _players[path];
    if (entry != null) {
      try {
        entry.player.play();
        // 监听当前player的播放状态流，同步_isPlaying
        _playingSubscription?.cancel();
        _playingSubscription = entry.player.stream.playing.listen((playing) {
          if (mounted && _isPlaying != playing) {
            _isPlaying = playing;
            setState(() {});
          }
        });
        // 监听视频结束事件，根据 PlayMode 决定行为
        _completedSubscription?.cancel();
        _completedSubscription = entry.player.stream.completed.listen((completed) {
          if (!mounted || !completed) return;
          _handleVideoCompleted(entry.player);
        });
        // 弹幕时间轴由当前播放器进度驱动
        _danmakuPositionSub?.cancel();
        _danmakuPositionSub = entry.player.stream.position.listen((position) {
          _danmaku.syncTimeline(position.inMilliseconds / 1000.0);
        });
        _loadDanmakuFor(path);
      } catch (_) {}
      // 应用音量
      entry.player.setVolume(_volume);
    }
    // 倍速与音量一样跨页继承（对未缓存的路径会在下次播放时生效）
    final rate = context.read<VideoPlayerProvider>().playbackRate;
    if (rate != 1.0) _players[path]?.player.setRate(rate);
  }

  /// 处理视频结束事件 (根据 PlayMode 决定)
  void _handleVideoCompleted(Player player) {
    if (!mounted) return;
    final config = context.read<ConfigProvider>().config;
    final vp = context.read<VideoPlayerProvider>();
    switch (config.playMode) {
      case PlayMode.loopOne:
        // 单视频循环: 跳到开头继续播放
        player.seek(Duration.zero);
        player.play();
        break;
      case PlayMode.loop:
        // 列表循环: 跳到下一个,末尾时回到开头
        if (vp.displayList.isEmpty) return;
        final nextIndex = (_currentPageIndex + 1) % vp.displayList.length;
        _pageController.jumpToPage(nextIndex);
        break;
      case PlayMode.normal:
        // 播完即停: 回到开头并暂停，再次点击屏幕即可从头重播
        player.pause();
        player.seek(Duration.zero);
        setState(() => _isPlaying = false);
        ToastUtil.show(context, '播放完成');
        break;
    }
  }

  Future<void> _initAndPlayVideo(String path) async {
    _players.getOrCreate(path);
    _playPlayer(path);
    // 续播：获取上次播放位置并跳转
    final resumePos = context.read<ResumeProvider>().getResumePosition(path);
    if (resumePos != null && resumePos.inSeconds > 0) {
      final entry = _players[path];
      if (entry != null) {
        // 等待播放器实际开始播放后再跳转（5秒超时保护）
        final sub = entry.player.stream.playing.firstWhere((p) => p)
            .timeout(const Duration(seconds: 5), onTimeout: () => false);
        sub.then((playing) {
          if (mounted && playing) entry.player.seek(resumePos);
        });
      }
    }
    // 启动自动保存播放进度
    final entry = _players[path];
    if (entry != null) {
      context.read<ResumeProvider>().startAutoSave(
        path,
        () => entry.player.state.position,
        () => entry.player.state.duration,
      );
    }
  }

  // ==================== 页面切换 ====================

  Future<void> _onPageChanged(int newIndex) async {
    final vp = context.read<VideoPlayerProvider>();
    if (vp.displayList.isEmpty || newIndex >= vp.displayList.length) return;
    if (newIndex == _currentPageIndex) return;

    final previousIndex = _currentPageIndex;
    _currentPageIndex = newIndex;

    final isFastScroll = (newIndex - previousIndex).abs() > 1;

    // 1. 暂停所有视频（确保只有一个音频在播放）
    _players.pauseAll();

    // 2. 快速滑动：激进销毁非目标页播放器
    final pathList = vp.displayPathList;
    if (isFastScroll) {
      final targetPath = newIndex < pathList.length ? pathList[newIndex] : null;
      _players.retainOnly(targetPath);
    }

    // 3. 管理滑动窗口（预加载页创建后处于暂停状态）
    await _players.manageWindow(newIndex, pathList);
    if (!mounted) return;

    // 4. 仅播放当前视频（预加载页保持暂停）
    _playPlayer(pathList[newIndex]);

    // 5. 通知 provider 更新当前索引（仅更新索引，不操作player避免双重播放）
    vp.updateCurrentIndex(newIndex);

    // 6. 更新续播自动保存目标
    if (newIndex < vp.displayList.length) {
      final newEntry = _players[pathList[newIndex]];
      if (newEntry != null) {
        context.read<ResumeProvider>().startAutoSave(
          vp.displayList[newIndex].path,
          () => newEntry.player.state.position,
          () => newEntry.player.state.duration,
        );
      }
    }

    if (mounted) setState(() {});
  }

  void _togglePlayPause() {
    final entry = _currentEntry;
    if (entry != null) {
      entry.player.playOrPause();
      // _isPlaying 由 player.stream.playing 监听自动同步，无需手动设置
    }
  }

  /// 单击：切换播放/暂停并刷新 UI（底部区不再放播放按钮，播放状态只靠点击画面控制）
  void _onSingleTap() {
    _togglePlayPause();
    _showUi();
  }

  /// 显示UI并启动自动隐藏计时器
  void _showUi() {
    setState(() => _isUiVisible = true);
    _resetUiHideTimer();
  }

  /// 重置UI自动隐藏计时器（3秒后隐藏）
  void _resetUiHideTimer() {
    // PopupMenu 打开期间不重置,避免菜单还没选完就自动隐藏
    if (_isMenuOpen) return;
    _uiHideTimer?.cancel();
    _uiHideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _isPlaying && !_isMenuOpen) {
        setState(() => _isUiVisible = false);
      }
    });
  }

  /// 鼠标移动回调 (桌面端)
  void _onMouseMove(PointerHoverEvent e) {
    if (_lastMousePos == e.position) return;
    _lastMousePos = e.position;
    if (!_isUiVisible) {
      setState(() => _isUiVisible = true);
    }
    _resetUiHideTimer();
  }

  /// 标记 PopupMenu 打开 (在鼠标移动回调里暂停计时器)
  void _onMenuOpen() {
    _isMenuOpen = true;
    _uiHideTimer?.cancel();
  }

  /// 标记 PopupMenu 关闭
  void _onMenuClose() {
    _isMenuOpen = false;
    _resetUiHideTimer();
  }

  // ==================== PlayerShortcutHandler 实现 ====================

  @override
  void togglePlayPause() => _togglePlayPause();

  @override
  void toggleFullscreen() => togglePlayerFullscreen();

  @override
  void exitFullscreen() => exitPlayerFullscreen();

  @override
  void seek(Duration delta) {
    final entry = _currentEntry;
    if (entry == null) return;
    final cur = entry.player.state.position;
    final dur = entry.player.state.duration;
    final target = cur + delta;
    final clamped = target < Duration.zero
      ? Duration.zero
      : (target > dur ? dur : target);
    entry.player.seek(clamped);
  }

  @override
  void seekToFraction(double fraction) {
    final entry = _currentEntry;
    if (entry == null) return;
    final dur = entry.player.state.duration;
    entry.player.seek(Duration(milliseconds: (fraction * dur.inMilliseconds).round()));
  }

  @override
  void setVolume(double delta) {
    setState(() {
      _volume = (_volume + delta).clamp(0.0, 100.0);
      if (_volume > 0) _lastNonZeroVolume = _volume;
    });
    final entry = _currentEntry;
    entry?.player.setVolume(_volume);
  }

  @override
  void toggleMute() {
    setState(() {
      if (_volume > 0) {
        _lastNonZeroVolume = _volume;
        _volume = 0;
      } else {
        _volume = _lastNonZeroVolume;
      }
    });
    final entry = _currentEntry;
    entry?.player.setVolume(_volume);
  }

  @override
  void next() {
    final vp = context.read<VideoPlayerProvider>();
    if (_currentPageIndex < vp.displayList.length - 1) {
      _pageController.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
    }
  }

  @override
  void previous() {
    if (_currentPageIndex > 0) {
      _pageController.previousPage(duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
    }
  }

  @override
  void showUi() => _showUi();

  /// 双击点赞：如果已收藏只触发动画，如果未收藏则收藏+动画
  void _onDoubleTapLike() {
    final vp = context.read<VideoPlayerProvider>();
    final currentPath = vp.currentVideo?.path;
    if (currentPath != null) {
      final fp = context.read<FavoriteProvider>();
      if (!fp.isFavorite(currentPath)) {
        fp.toggleFavorite(currentPath, vp.currentIndex);
      }
    }
    // 触发红心动画 (随机横向偏移 ±16)
    final id = _likeAnimationIdCounter++;
    final randX = (id * 37) % 33 - 16;
    setState(() {
      _likeAnimations.add(_LikeAnimation(id: id, randomOffsetX: randX));
    });
    // 1秒后移除动画
    Future.delayed(const Duration(milliseconds: 1000), () {
      if (mounted) {
        setState(() {
          _likeAnimations.removeWhere((a) => a.id == id);
        });
      }
    });
  }

  // ==================== UI 构建 ====================

  /// 饱和度滤镜：saturation=100为正常，0为灰度，200为超饱和
  Widget _buildVideoWithSaturation(Widget videoWidget, double saturation) {
    if (saturation == 100) return videoWidget;
    final s = saturation / 100;
    final r = 0.2126 * (1 - s);
    final g = 0.7152 * (1 - s);
    final b = 0.0722 * (1 - s);
    return ColorFiltered(
      colorFilter: ColorFilter.matrix(<double>[
        r + s,  g,      b,      0, 0,
        r,      g + s,  b,      0, 0,
        r,      g,      b + s,  0, 0,
        0,      0,      0,      1, 0,
      ]),
      child: videoWidget,
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget body = Scaffold(
      backgroundColor: Colors.black,
      body: Consumer<VideoPlayerProvider>(
        builder: (context, vp, _) {
          if (vp.displayList.isEmpty) {
            return _buildEmptyState(context);
          }

          final pathList = vp.displayPathList;
          final config = context.watch<ConfigProvider>().config;
          final saturation = config.saturation;
          final fit = _boxFitOf(config.videoFit);

          return Stack(
            children: [
              // 垂直滑动 PreloadPageView
              PreloadPageView.builder(
                controller: _pageController,
                scrollDirection: Axis.vertical,
                physics: context.watch<ConfigProvider>().config.swipeAnimationEnabled ? const QuickerScrollPhysics() : const BouncingScrollPhysics(),
                itemCount: vp.displayList.length,
                preloadPagesCount: 1,
                onPageChanged: (i) {
                  _onPageChanged(i);
                },
                itemBuilder: (context, index) {
                  return RepaintBoundary(
                    child: _buildVideoPage(index, pathList[index], saturation, fit),
                  );
                },
              ),

              // UI叠加层 (非手势模式时显示，自动隐藏)
              if (!vp.isGestureMode)
                AnimatedOpacity(
                  opacity: _isUiVisible ? config.uiOpacity : 0.0,
                  duration: const Duration(milliseconds: 300),
                  child: IgnorePointer(
                    ignoring: !_isUiVisible,
                    child: Stack(
                      children: [
                        _buildTopBar(vp),
                        _buildBottomBar(vp),
                        const Positioned(top: 60, right: 12, child: TimerDisplay()),
                      ],
                    ),
                  ),
                ),

              // 手势模式退出提示
              if (vp.isGestureMode)
                Positioned(
                  top: 40, left: 0, right: 0,
                  child: GestureDetector(
                    onTap: () => vp.exitGestureMode(),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      color: Colors.black54,
                      child: const Text('点击退出手势模式', style: TextStyle(color: Colors.white70), textAlign: TextAlign.center),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );

    // 桌面端: 包装鼠标移动检测 + 快捷键
    if (PlatformUtils.isDesktop) {
      body = MouseRegion(
        onHover: _onMouseMove,
        child: PlayerShortcutScope(
          handler: this,
          isFullscreen: playerFullscreen,
          onShowUi: _showUi,
          child: body,
        ),
      );
    }

    return body;
  }

  void _showVolumeSlider() {
    final entry = _currentEntry;
    if (entry == null) return;
    showPlayerVolumeDialog(
      context,
      volume: _volume,
      onChanged: (v) {
        if (!mounted) return;
        setState(() {
          _volume = v;
          if (v > 0) _lastNonZeroVolume = v;
        });
        entry.player.setVolume(v);
      },
    );
  }

  static BoxFit _boxFitOf(VideoFitMode mode) {
    switch (mode) {
      case VideoFitMode.cover:
        return BoxFit.cover;
      case VideoFitMode.fitWidth:
        return BoxFit.fitWidth;
      case VideoFitMode.fitHeight:
        return BoxFit.fitHeight;
      case VideoFitMode.contain:
        return BoxFit.contain;
    }
  }

  Widget _buildVideoLayerBody(PlayerCacheEntry? entry, double saturation, BoxFit fit) {
    if (entry == null) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    return _buildVideoWithSaturation(
      Video(
        controller: entry.controller,
        fit: fit,
        controls: NoVideoControls,
        subtitleViewConfiguration: const SubtitleViewConfiguration(visible: true),
      ),
      saturation,
    );
  }

  Widget _buildVideoPage(int index, String path, double saturation, BoxFit fit) {
    // 挂起期间不重建播放器，否则刚释放的实例会立刻被 build 创建回来
    if (_isSuspended) return const SizedBox.expand();
    final entry = _players.getOrCreate(path);
    final isCurrentPage = index == _currentPageIndex;

    // 非当前页不渲染Video widget，节省GPU资源
    if (!isCurrentPage) {
      return const SizedBox.expand();
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        // 视频渲染层：未旋转时铺满全屏，由 Video 按 fit 适配真实比例
        if (_rotationState == 0)
          Positioned.fill(
            child: _buildVideoLayerBody(entry, saturation, fit),
          )
        else
          // 手动旋转三态：仍按 16:9 盒 + 缩放渲染
          Center(
            child: Transform.rotate(
              angle: -math.pi / 2,
              child: Transform.scale(
                scale: _rotationState == 1 ? 1.8 : 2.24,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: _buildVideoLayerBody(entry, saturation, fit),
                ),
              ),
            ),
          ),

        // 点击交互层 - 仅 onTap，不拦截 drag，让垂直滑动穿透到 PageView
        if (isCurrentPage && !PlatformUtils.isDesktop)
          Positioned.fill(
            child: PlaybackGestureDetector(
              player: entry?.player,
              onVolumeChanged: (v) {
                if (mounted) {
                  setState(() {
                    _volume = v;
                    if (v > 0) _lastNonZeroVolume = v;
                  });
                }
              },
              onSingleTap: _onSingleTap,
              onDoubleTap: _onDoubleTapLike,
              onHorizontalDragEnd: (details) {
                if (details.primaryVelocity != null && details.primaryVelocity! < -300) {
                  _captureScreenshot();
                }
              },
              child: const SizedBox.expand(),
            ),
          ),
        // 桌面端: 保持原有轻量 GestureDetector (无手势控制)
        if (isCurrentPage && PlatformUtils.isDesktop)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _onSingleTap,
              onDoubleTap: _onDoubleTapLike,
              onHorizontalDragEnd: (details) {
                if (details.primaryVelocity != null && details.primaryVelocity! < -300) {
                  _captureScreenshot();
                }
              },
            ),
          ),

        // 双击红心动画层
        if (isCurrentPage)
          IgnorePointer(
            child: _LikeAnimationOverlay(animations: _likeAnimations),
          ),

        // 暂停图标 (弹入动效)
        AnimatedOpacity(
          duration: AppTheme.durMedium,
          curve: AppTheme.curveEmphasized,
          opacity: (isCurrentPage && !_isPlaying) ? 1.0 : 0.0,
          child: IgnorePointer(
            ignoring: isCurrentPage && _isPlaying,
            child: Center(
              child: AnimatedScale(
                duration: AppTheme.durMedium,
                curve: AppTheme.curveEmphasized,
                scale: (isCurrentPage && !_isPlaying) ? 1.0 : 0.6,
                child: GestureDetector(
                  onTap: _togglePlayPause,
                  child: GlassContainer(
                    decoration: GlassDecoration.strong.copyWith(
                      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                    ),
                    padding: const EdgeInsets.all(20),
                    child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 56),
                  ),
                ),
              ),
            ),
          ),
        ),

        // 弹幕覆盖层 (仅当前页)
        if (isCurrentPage)
          const IgnorePointer(
            child: DanmakuOverlay(),
          ),

        // 播放错误提示 (仅当前页且该播放器报错时)
        if (isCurrentPage && entry != null && entry.error != null)
          _buildPlaybackError(entry, p.basename(path)),
      ],
    );
  }

  Widget _buildPlaybackError(PlayerCacheEntry entry, String fileName) {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.88),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 44),
                const SizedBox(height: 14),
                const Text(
                  '无法播放',
                  style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text(
                  fileName,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 10),
                Text(
                  entry.error!,
                  style: const TextStyle(color: Colors.white38, fontSize: 11, height: 1.35),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 22),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _retryCurrentVideo,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('重试'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white30),
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: _skipCurrentVideo,
                      icon: const Icon(Icons.skip_next_rounded, size: 18),
                      label: const Text('跳过'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white30),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _retryCurrentVideo() {
    final entry = _currentEntry;
    final video = context.read<VideoPlayerProvider>().currentVideo;
    if (entry == null || video == null) return;
    setState(() => entry.error = null);
    entry.player.open(Media(video.path));
    _loadSubtitles(entry.player, video.path);
    _playPlayer(video.path);
  }

  /// 仅把当前视频移出本次播放列表，不删除磁盘文件
  void _skipCurrentVideo() {
    final vp = context.read<VideoPlayerProvider>();
    final current = vp.currentVideo;
    if (current == null) return;
    final updated = vp.displayList.where((v) => v.path != current.path).toList();
    final targetIndex = updated.isEmpty ? 0 : _currentPageIndex.clamp(0, updated.length - 1);
    _players.remove(current.path);
    vp.removeFromDisplay(current.path);
    if (!mounted) return;
    if (updated.isEmpty) {
      _currentPageIndex = 0;
      setState(() {});
      return;
    }
    _currentPageIndex = targetIndex;
    _pageController.jumpToPage(targetIndex);
    _initAndPlayVideo(updated[targetIndex].path);
  }

  /// 控制条背景。渐变单独放一层并 IgnorePointer：BoxDecoration.hitTest 对无圆角的
  /// 矩形恒为 true，若让它包在内容外面，整条控制条的空白处都会吃掉点击，
  /// 视频层"点画面切播放/暂停"就失效了。
  Widget _barWithBackdrop({required List<Color> colors, required Widget child}) {
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: colors,
                  stops: const [0.0, 1.0],
                ),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        child,
      ],
    );
  }

  Widget _buildTopBar(VideoPlayerProvider vp) {
    return Positioned(
      top: 0, left: 0, right: 0,
      child: _barWithBackdrop(
        colors: const [Colors.black, Colors.transparent],
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
            child: Row(
              children: [
                // 列表/收藏模式时显示退出按钮，否则显示列表按钮
                if (vp.isListMode || vp.isFavoriteMode)
                  PlayerGlassIconButton(
                    icon: Icons.arrow_back,
                    tooltip: vp.isFavoriteMode ? '退出收藏模式' : '退出列表模式',
                    onPressed: () {
                      vp.exitSubMode();
                      if (mounted) {
                        _pageController.jumpToPage(vp.currentIndex.clamp(0, vp.displayList.length - 1));
                        setState(() {});
                      }
                    },
                  )
                else ...[
                  PlayerGlassIconButton(
                    icon: Icons.arrow_back,
                    tooltip: '返回',
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 8),
                  PlayerGlassIconButton(
                    icon: Icons.playlist_play_rounded,
                    tooltip: '视频列表',
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VideoListPage())),
                  ),
                ],
                if (vp.isListMode || vp.isFavoriteMode) ...[
                  const SizedBox(width: 8),
                  // 模式标识
                  GlassContainer(
                    decoration: GlassDecoration.subtle.copyWith(
                      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Text(
                      vp.isFavoriteMode ? '收藏模式' : '列表模式',
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
                const Spacer(),
                IgnorePointer(child: RealTimeCounter()),
                const SizedBox(width: 8),
                PlayerGlassIconButton(
                  icon: playerFullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                  tooltip: playerFullscreen ? '退出全屏' : '全屏',
                  onPressed: toggleFullscreen,
                ),
                const SizedBox(width: 8),
                PlayerGlassIconButton(
                  icon: Icons.settings_rounded,
                  tooltip: '视频设置',
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VideoSettingsPage())),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 底部区：右侧操作栏在上，下面是视频信息 + 进度条。
  /// 右侧栏独立成块而不是与进度条并排，进度条才能占满整行宽度。
  Widget _buildBottomBar(VideoPlayerProvider vp) {
    final currentEntry = _currentEntry;
    final config = context.watch<ConfigProvider>().config;

    return Positioned(
      bottom: 0, left: 0, right: 0,
      child: _barWithBackdrop(
        colors: const [Colors.transparent, Colors.black],
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: _buildRightActionBar(vp),
                ),
                const SizedBox(height: 8),
                // 视频信息
                if (vp.currentVideo != null)
                  Opacity(
                    opacity: config.nameOpacity,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if ((vp.currentVideo!.bloggerName ?? '').isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '@${vp.currentVideo!.bloggerName}',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: config.fontSize + 2,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        TextEffects.build(
                          text: vp.currentVideo!.fileName,
                          effectType: config.textEffect,
                          textColor: config.textColor,
                          fontSize: config.fontSize,
                          maxLines: 1,
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                // 进度条（含当前时间与总时长文本）
                ModernProgressBar(
                  player: currentEntry?.player,
                  showTimeBubble: false,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 右侧竖排操作栏（仿抖音布局），常驻在底部区上方
  Widget _buildRightActionBar(VideoPlayerProvider vp) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 收藏红心
        FavoriteButton(videoPath: vp.currentVideo?.path ?? '', index: vp.currentIndex),
        const SizedBox(height: 8),
        // 截图
        PlayerSideButton(
          glass: true,
          icon: Icons.camera_alt_rounded,
          label: '截图',
          onTap: _captureScreenshot,
        ),
        const SizedBox(height: 8),
        // 旋转
        PlayerSideButton(
          glass: true,
          icon: _rotationState == 0 ? Icons.screen_rotation : Icons.screen_lock_rotation,
          label: _rotationState == 0 ? '横屏' : '恢复',
          onTap: () => setState(() => _rotationState = (_rotationState + 1) % 3),
        ),
        const SizedBox(height: 8),
        // 弹幕开关
        Consumer<DanmakuProvider>(
          builder: (context, dp, _) => PlayerSideButton(
            glass: true,
            icon: Icons.subtitles,
            label: dp.isEnabled ? '弹幕开' : '弹幕关',
            onTap: () => dp.toggle(),
            isActive: dp.isEnabled,
          ),
        ),
        const SizedBox(height: 8),
        // 弹幕设置
        PlayerSideButton(
          glass: true,
          icon: Icons.tune_rounded,
          label: '弹幕设置',
          onTap: _showDanmakuSettings,
        ),
        const SizedBox(height: 8),
        // 倍速
        PlayerSpeedButton(
          glass: true,
          rate: vp.playbackRate,
          onMenuOpen: _onMenuOpen,
          onMenuClose: _onMenuClose,
          onSelected: (rate) {
            final entry = _currentEntry;
            if (entry != null) entry.player.setRate(rate);
            vp.setPlaybackRate(rate);
          },
        ),
        const SizedBox(height: 8),
        _buildMoreMenu(vp),
      ],
    );
  }

  Widget _buildMoreMenu(VideoPlayerProvider vp) {
    return Listener(
      onPointerDown: (_) => _onMenuOpen(),
      child: PopupMenuButton<String>(
        onCanceled: _onMenuClose,
        icon: GlassContainer(
          decoration: GlassDecoration.subtle.copyWith(
            borderRadius: BorderRadius.circular(AppTheme.radiusFull),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: const Icon(Icons.more_horiz_rounded, color: Colors.white, size: 22),
        ),
        onSelected: (value) {
          _onMenuClose();
          _onMoreMenuSelected(value, vp);
        },
        itemBuilder: (_) => [
        const PopupMenuItem(value: 'next', child: Text('下一个')),
        const PopupMenuItem(value: 'delete', child: Text('删除', style: TextStyle(color: Colors.red))),
        // 音量只在桌面端菜单里出现（移动端上下滑动直接调音量）
        if (PlatformUtils.isDesktop)
          PopupMenuItem(
            value: 'volume',
            child: Row(
              children: [
                Icon(playerVolumeIcon(_volume), size: 18),
                const SizedBox(width: 8),
                Text('音量 ${_volume.toInt()}%'),
              ],
            ),
          ),
        const PopupMenuItem(value: 'jump', child: Text('跳转')),
        const PopupMenuItem(value: 'timer', child: Text('定时器')),
        const PopupMenuItem(value: 'notebook', child: Text('笔记本')),
        const PopupMenuItem(value: 'gesture', child: Text('手势模式')),
        if (!vp.isFavoriteMode)
          const PopupMenuItem(value: 'favorite_mode', child: Text('收藏模式')),
        if (vp.isListMode || vp.isFavoriteMode)
          const PopupMenuItem(value: 'exit_sub', child: Text('退出子模式')),
      ],
      ),
    );
  }

  void _onMoreMenuSelected(String value, VideoPlayerProvider vp) {
    switch (value) {
      case 'next':
        if (_currentPageIndex < vp.displayList.length - 1) {
          _pageController.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
        }
        break;
      case 'delete':
        _showDeleteConfirm(vp);
        break;
      case 'volume':
        _showVolumeSlider();
        break;
      case 'jump':
        _showJumpDialog(vp);
        break;
      case 'timer':
        _showTimerDialog(context.read<TimerProvider>());
        break;
      case 'notebook':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const NotebookPage()));
        break;
      case 'gesture':
        vp.enterGestureMode();
        break;
      case 'favorite_mode':
        final fp = context.read<FavoriteProvider>();
        if (fp.favorites.isNotEmpty) {
          final favVideos = fp.favorites.map((f) => VideoItem.fromPath(f.filePath, f.index)).toList();
          vp.enterFavoritePlayMode(favVideos);
          if (mounted) {
            _pageController.jumpToPage(0);
            setState(() {});
          }
        }
        break;
      case 'exit_sub':
        vp.exitSubMode();
        if (mounted) {
          _pageController.jumpToPage(vp.currentIndex.clamp(0, vp.displayList.length - 1));
          setState(() {});
        }
        break;
    }
  }

  void _showDanmakuSettings() {
    showDanmakuSettingsSheet(context, onPickFile: _pickDanmakuFile);
  }

  Future<void> _showDeleteConfirm(VideoPlayerProvider vp) async {
    final currentVideo = vp.currentVideo;
    if (currentVideo == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: '删除视频',
      content: '确定删除 "${currentVideo.fileName}" 吗？\n此操作不可撤销。',
      confirmLabel: '删除',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final deletedPath = currentVideo.path;
    // 先释放播放器再删除文件：Windows 上占用中的文件无法删除
    _players.remove(deletedPath);
    final config = context.read<ConfigProvider>().config;
    final videoRepo = VideoRepository(FileService(customVideoDir: config.customVideoDir));
    await videoRepo.deleteVideo(deletedPath);
    if (!mounted) return;
    final resume = context.read<ResumeProvider>();
    final favorites = context.read<FavoriteProvider>();
    resume.stopAutoSave();
    await resume.clearRecord(deletedPath);
    await favorites.removeFavorite(deletedPath);
    if (!mounted) return;
    vp.removeVideoEverywhere(deletedPath);
    if (vp.displayList.isEmpty) {
      _currentPageIndex = 0;
      setState(() {});
    } else {
      _currentPageIndex = vp.currentIndex;
      _pageController.jumpToPage(_currentPageIndex);
      _initAndPlayVideo(vp.displayList[_currentPageIndex].path);
    }
    if (mounted) {
      ToastUtil.show(context, '已删除 ${currentVideo.fileName}');
      context.read<DeviceProvider>().vibrate();
    }
  }

  void _showJumpDialog(VideoPlayerProvider vp) {
    final totalVideos = vp.displayList.length;
    if (totalVideos == 0) return;
    final controller = TextEditingController(text: '${_currentPageIndex + 1}');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('跳转视频 (共$totalVideos个)'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: '输入视频序号',
                  suffixIcon: Icon(Icons.edit, size: 18),
                ),
                onSubmitted: (_) => Navigator.pop(ctx),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _jumpAdjustButton(ctx, controller, -1000, totalVideos),
                  _jumpAdjustButton(ctx, controller, -100, totalVideos),
                  _jumpAdjustButton(ctx, controller, -10, totalVideos),
                  _jumpAdjustButton(ctx, controller, -1, totalVideos),
                  _jumpAdjustButton(ctx, controller, 1, totalVideos),
                  _jumpAdjustButton(ctx, controller, 10, totalVideos),
                  _jumpAdjustButton(ctx, controller, 100, totalVideos),
                  _jumpAdjustButton(ctx, controller, 1000, totalVideos),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(
            onPressed: () {
              final target = int.tryParse(controller.text);
              if (target != null && target >= 1 && target <= totalVideos) {
                Navigator.pop(ctx);
                _pageController.jumpToPage(target - 1);
              } else {
                ToastUtil.show(context, '请输入1~$totalVideos的数字');
              }
            },
            child: const Text('跳转'),
          ),
        ],
      ),
    ).then((_) => controller.dispose());
  }

  Widget _jumpAdjustButton(BuildContext ctx, TextEditingController controller, int delta, int total) {
    final label = delta > 0 ? '+$delta' : '$delta';
    return OutlinedButton(
      onPressed: () {
        final current = int.tryParse(controller.text) ?? 1;
        final next = (current + delta).clamp(1, total);
        controller.text = '$next';
      },
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }

  /// 截取当前帧：优先保存到系统相册，失败或平台不支持时回退到应用截图目录。
  /// 右滑屏幕与右侧「截图」按钮共用。
  Future<void> _captureScreenshot() async {
    if (_isCapturingScreenshot) return;
    final entry = _currentEntry;
    if (entry == null) return;
    _isCapturingScreenshot = true;
    try {
      final bytes = await entry.player.screenshot(format: 'image/jpeg');
      if (bytes == null) {
        if (mounted) ToastUtil.show(context, '截图失败');
        return;
      }
      final result = await _screenshotService.saveJpeg(bytes);
      if (!mounted) return;
      if (!result.success) {
        ToastUtil.show(context, '截图失败');
      } else if (result.location == ScreenshotSaveLocation.gallery) {
        ToastUtil.show(context, '已保存到相册');
      } else if (result.galleryFailed) {
        ToastUtil.show(context, '相册不可用，已保存到截图目录');
      } else {
        ToastUtil.show(context, '已保存到截图目录');
      }
    } catch (e) {
      if (mounted) ToastUtil.show(context, '截图失败');
    } finally {
      _isCapturingScreenshot = false;
    }
  }

  void _showTimerDialog(TimerProvider tp) {
    showDialog(
      context: context,
      builder: (ctx) {
        final colorScheme = Theme.of(ctx).colorScheme;
        return AlertDialog(
          title: const Text('定时关闭'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (tp.isRunning) ...[
                Text('当前剩余: ${tp.remainingSeconds ~/ 60}分${tp.remainingSeconds % 60}秒', style: TextStyle(color: colorScheme.onSurfaceVariant)),
                const SizedBox(height: 12),
                TextButton(onPressed: () { tp.cancelTimer(); Navigator.pop(ctx); }, child: Text('取消定时', style: TextStyle(color: colorScheme.error))),
                const SizedBox(height: 8),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [10, 20, 30, 60, 90, 120].map((m) => OutlinedButton(
                  onPressed: () { tp.setTimer(m * 60); Navigator.pop(ctx); ToastUtil.show(context, '已设置$m分钟定时'); },
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4)),
                  child: Text('$m分'),
                )).toList(),
              ),
            ],
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('关闭'))],
        );
      },
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.video_library, size: 64, color: Colors.white24),
            const SizedBox(height: 16),
            const Text('暂无视频', style: TextStyle(color: Colors.white54, fontSize: 18)),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => _pickVideoFolder(context),
                icon: const Icon(Icons.folder_open),
                label: const Text('选择视频文件夹'),
                style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(16)),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _importVideos(context),
                icon: const Icon(Icons.video_call),
                label: const Text('导入视频文件'),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.all(16)),
              ),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage())),
              icon: const Icon(Icons.settings, size: 18),
              label: const Text('更多设置'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickVideoFolder(BuildContext context) async {
    // Android上选择文件夹需要MANAGE_EXTERNAL_STORAGE权限
    if (PlatformUtils.isAndroid) {
      try {
        final status = await Permission.manageExternalStorage.request();
        if (!status.isGranted && context.mounted) {
          ToastUtil.show(context, '需要存储管理权限才能选择文件夹');
          return;
        }
      } catch (_) {}
    }
    final dir = await FilePicker.platform.getDirectoryPath(dialogTitle: '选择视频文件夹');
    if (dir == null) return; // 用户取消选择
    if (context.mounted) {
      await context.read<ConfigProvider>().updateField(customVideoDir: dir);
      if (!context.mounted) return;
      ToastUtil.show(context, '已设置视频目录');
      await _loadVideos();
      // 扫描后如果仍无视频，提示用户
      if (context.mounted && context.read<VideoPlayerProvider>().displayList.isEmpty) {
        ToastUtil.show(context, '该目录下未找到视频文件');
      }
    }
  }

  Future<void> _importVideos(BuildContext context) async {
    // Android上需要存储权限
    if (PlatformUtils.isAndroid) {
      try {
        final status = await Permission.manageExternalStorage.request();
        if (!status.isGranted && context.mounted) {
          ToastUtil.show(context, '需要存储权限才能导入视频');
          return;
        }
      } catch (_) {}
    }
    final result = await FilePicker.platform.pickFiles(type: FileType.video, allowMultiple: true);
    if (result == null || result.files.isEmpty) return; // 用户取消选择
    if (!context.mounted) return;
    final config = context.read<ConfigProvider>().config;
    final fileService = FileService(customVideoDir: config.customVideoDir);
    final videoRepo = VideoRepository(fileService);
    int successCount = 0;
    int failCount = 0;
    for (final file in result.files) {
      if (file.path != null) {
        final destPath = await videoRepo.importVideo(file.path!);
        if (destPath != null) {
          successCount++;
        } else {
          failCount++;
        }
      }
    }
    if (context.mounted) {
      if (successCount > 0) {
        ToastUtil.show(context, '已导入 $successCount 个视频${failCount > 0 ? "，$failCount 个失败" : ""}');
        await _loadVideos();
      } else {
        ToastUtil.show(context, '导入失败，请检查存储权限和视频目录设置');
      }
    }
  }
}

// ==================== 双击红心动画 ====================

class _LikeAnimation {
  final int id;
  final int randomOffsetX;
  _LikeAnimation({required this.id, required this.randomOffsetX});
}

class _LikeAnimationOverlay extends StatelessWidget {
  final List<_LikeAnimation> animations;
  const _LikeAnimationOverlay({required this.animations});

  static const _duration = Duration(milliseconds: 900);

  @override
  Widget build(BuildContext context) {
    if (animations.isEmpty) return const SizedBox.shrink();
    return Stack(
      alignment: Alignment.center,
      children: animations.map((anim) {
        return TweenAnimationBuilder<double>(
          key: ValueKey(anim.id),
          tween: Tween(begin: 0.0, end: 1.0),
          duration: _duration,
          curve: Curves.easeOut,
          builder: (context, t, child) {
            // 缩放: 0 -> 1.2 (0~30%) -> 1.0 (30~100%)
            final scale = t < 0.3
                ? (t / 0.3) * 1.2
                : 1.2 - 0.2 * ((t - 0.3) / 0.7);
            // 透明度: 1 -> 0 (50%~100%)
            final opacity = t < 0.5 ? 1.0 : 1.0 - ((t - 0.5) / 0.5);
            // 上浮
            final dy = -t * 90.0;
            return Transform.translate(
              offset: Offset(anim.randomOffsetX.toDouble(), dy),
              child: Transform.scale(
                scale: scale,
                child: Opacity(
                  opacity: opacity.clamp(0.0, 1.0),
                  child: child,
                ),
              ),
            );
          },
          child: const Icon(
            Icons.favorite_rounded,
            color: Colors.redAccent,
            size: 96,
            shadows: [Shadow(color: Colors.black54, blurRadius: 12)],
          ),
        );
      }).toList(),
    );
  }
}
