import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:preload_page_view/preload_page_view.dart';
import '../../providers/online_provider.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/device_performance.dart';
import '../../core/utils/toast_util.dart';
import '../widgets/modern_progress_bar.dart';
import '../widgets/favorite_button.dart';
import '../widgets/category_picker_sheet.dart';
import '../widgets/online_feed_widgets.dart';
import '../widgets/glass_panel.dart';
import '../../data/services/subtitle_service.dart';
import '../player/player_pool.dart';
import '../player/player_widgets.dart';

/// 抖音式垂直滑动视频页面
///
/// 参考实现：
/// - mjl0602/flutter_tiktok: 自定义滚动物理 + AbsorbPointer 手势冲突解决
/// - FlutterWiz/flutter_video_feed: PreloadPageView + LRU缓存 + 滑动窗口管理
class OnlineVideoSwipePage extends StatefulWidget {
  const OnlineVideoSwipePage({super.key});

  @override
  State<OnlineVideoSwipePage> createState() => _OnlineVideoSwipePageState();
}

class _OnlineVideoSwipePageState extends State<OnlineVideoSwipePage>
    with WidgetsBindingObserver {
  // --- 控制器 ---
  final PreloadPageController _pageController = PreloadPageController();

  // --- LRU 播放器池 ---
  late final PlayerPool<int> _players;

  // --- 状态 ---
  int _currentPageIndex = 0;
  bool _isPlaying = true;
  bool _isAppActive = true;
  bool _hasInitialized = false;
  int _rotationState = 0; // 0=正常, 1=横屏1.8x, 2=横屏2.24x
  double _playbackRate = 1.0;
  StreamSubscription<bool>? _playingSubscription;

  @override
  void initState() {
    super.initState();
    _players = PlayerPool<int>(
      maxCacheSize: DevicePerformance.profile.playerCacheSize, // 低端档位减少播放器缓存
      mediaOf: (index) {
        final urls = context.read<OnlineProvider>().videoUrlList;
        return index >= 0 && index < urls.length ? urls[index] : null;
      },
      onEntryCreated: (_, entry) => SubtitleService.loadEmbeddedAfter(
        const Duration(milliseconds: 500),
        entry.player,
        isActive: () => mounted,
      ),
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playingSubscription?.cancel();
    _pageController.dispose();
    _players.disposeAll();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasActive = _isAppActive;
    _isAppActive = state == AppLifecycleState.resumed;

    if (!_isAppActive && wasActive) {
      // 进入后台：暂停所有视频
      _players.pauseAll();
    } else if (_isAppActive && !wasActive) {
      // 恢复前台：播放当前视频
      _playPlayer(_currentPageIndex);
    }
  }

  // ==================== 播放器管理 ====================

  /// 播放指定索引的视频，并监听其播放状态流同步UI
  void _playPlayer(int index) {
    final entry = _players[index];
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
      } catch (_) {}
    }
  }

  // ==================== 页面切换 ====================

  Future<void> _onPageChanged(int newIndex) async {
    if (newIndex == _currentPageIndex) return;

    final previousIndex = _currentPageIndex;
    _currentPageIndex = newIndex;

    // 检测快速滑动（跳页）
    final isFastScroll = (newIndex - previousIndex).abs() > 1;

    // 1. 暂停所有视频（确保只有一个音频在播放）
    _players.pauseAll();

    // 2. 快速滑动：激进销毁非目标页播放器
    if (isFastScroll) {
      _players.retainOnly(newIndex);
    }

    // 3. 管理滑动窗口（预加载页创建后处于暂停状态）
    final op = context.read<OnlineProvider>();
    await _players.manageWindow(
      newIndex,
      [for (var i = 0; i < op.videoUrlList.length; i++) i],
    );

    // 4. 仅播放当前视频（预加载页保持暂停）
    _playPlayer(newIndex);

    if (mounted) setState(() {});

    // 5. 通知 provider 预加载更多
    op.onVideoPageChanged(newIndex);
  }

  void _togglePlayPause() {
    final entry = _players[_currentPageIndex];
    if (entry != null) {
      entry.player.playOrPause();
      // _isPlaying 由 player.stream.playing 监听自动同步，无需手动设置
    }
  }

  // ==================== UI 构建 ====================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Consumer<OnlineProvider>(
        builder: (context, op, _) {
          if (op.isLoading && op.videoUrlList.isEmpty) {
            return const OnlineLoadingView(label: '加载视频中...');
          }

          if (op.error != null && op.videoUrlList.isEmpty) {
            return OnlineErrorView(
              message: op.error!,
              onRetry: () => op.initVideoSwipeList(
                op.currentCategoryId ?? AppConstants.defaultVideoCategoryId,
                categoryName: op.currentCategoryName ?? '',
              ),
            );
          }

          final videoList = op.videoUrlList;
          if (videoList.isEmpty) return const SizedBox();

          return Stack(
            children: [
              // 垂直滑动 PreloadPageView（预构建前后页面，消除白屏）
              PreloadPageView.builder(
                controller: _pageController,
                scrollDirection: Axis.vertical,
                physics: const QuickerScrollPhysics(), // 自定义快速滚动物理
                itemCount: videoList.length,
                preloadPagesCount: 1, // 预构建前后1页
                onPageChanged: _onPageChanged,
                itemBuilder: (context, index) {
                  final url = videoList[index];
                  return RepaintBoundary(
                    child: _buildVideoPage(index, url),
                  );
                },
              ),

              // 顶部栏
              OnlineTopBar(
                categoryName: op.currentCategoryName ?? '',
                currentIndex: _currentPageIndex,
                totalCount: videoList.length,
                trailing: IconButton(
                  icon: const Icon(Icons.history, color: Colors.white70, size: 20),
                  tooltip: '会话记录',
                  onPressed: _showSessionList,
                ),
              ),

              // 底部控制栏（进度条+倍速+旋转）
              _buildBottomBar(videoList),

              // 右侧操作栏
              _buildRightActionBar(videoList),
            ],
          );
        },
      ),
    );
  }

  Widget _buildVideoPage(int index, String url) {
    final isCurrentPage = index == _currentPageIndex;

    // 非当前页：渲染黑屏占位，不创建/渲染Video widget，避免UI重叠
    if (!isCurrentPage) {
      return const SizedBox.expand();
    }

    final entry = _players.getOrCreate(index);

    if (!_hasInitialized && entry != null) {
      _hasInitialized = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _playPlayer(index);
      });
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        // 视频渲染层 - 应用旋转/缩放变换
        Center(
          child: Transform.rotate(
            angle: _rotationState == 0 ? 0 : -math.pi / 2,
            child: Transform.scale(
              scale: _rotationState == 0 ? 1.0 : (_rotationState == 1 ? 1.8 : 2.24),
              child: AspectRatio(
                aspectRatio: _rotationState == 0 ? 9 / 16 : 16 / 9,
                child: entry != null
                    ? Video(
                        controller: entry.controller,
                        controls: NoVideoControls,
                        subtitleViewConfiguration: const SubtitleViewConfiguration(visible: true),
                      )
                    : const Center(child: CircularProgressIndicator(color: Colors.white)),
              ),
            ),
          ),
        ),

        // 点击交互层 - 仅 onTap，不拦截 drag，让垂直滑动穿透到 PageView
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _togglePlayPause,
          ),
        ),

        // 暂停图标
        if (!_isPlaying)
          Center(
            child: GestureDetector(
              onTap: _togglePlayPause,
              child: Container(
                decoration: const BoxDecoration(
                  color: Colors.black38,
                  shape: BoxShape.circle,
                ),
                padding: const EdgeInsets.all(16),
                child: const Icon(Icons.play_arrow, color: Colors.white, size: 48),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRightActionBar(List<String> videoList) {
    final currentUrl = _currentPageIndex < videoList.length ? videoList[_currentPageIndex] : '';
    return Positioned(
      right: 12,
      bottom: MediaQuery.of(context).size.height * 0.3,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 收藏按钮
          if (currentUrl.isNotEmpty)
            FavoriteButton(videoPath: currentUrl, index: _currentPageIndex),
          const SizedBox(height: 20),
          PlayerSideButton(icon: Icons.refresh, label: '换一个', onTap: () {
            final entry = _players[_currentPageIndex];
            if (entry != null && _currentPageIndex < videoList.length) {
              entry.player.open(Media(videoList[_currentPageIndex]));
            }
          }),
          const SizedBox(height: 20),
          PlayerSideButton(icon: Icons.swap_horiz, label: '切换', onTap: _showCategoryPicker),
          const SizedBox(height: 20),
          // 旋转按钮
          PlayerSideButton(
            icon: _rotationState == 0 ? Icons.screen_rotation : Icons.screen_lock_rotation,
            label: _rotationState == 0 ? '横屏' : '恢复',
            onTap: () => setState(() => _rotationState = (_rotationState + 1) % 3),
          ),
          const SizedBox(height: 20),
          // 下载按钮
          PlayerSideButton(icon: Icons.download, label: '下载', onTap: () => _downloadCurrentVideo(videoList)),
        ],
      ),
    );
  }

  Widget _buildBottomBar(List<String> videoList) {
    final currentEntry = _players[_currentPageIndex];
    return Positioned(
      bottom: 0, left: 0, right: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 进度条
              ModernProgressBar(
                player: currentEntry?.player,
                showTimeBubble: false,
              ),
              const SizedBox(height: 4),
              // 倍速 + 视频序号
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // 倍速按钮
                  PlayerSpeedButton(
                    rate: _playbackRate,
                    onSelected: (rate) {
                      final entry = _players[_currentPageIndex];
                      if (entry != null) entry.player.setRate(rate);
                      setState(() => _playbackRate = rate);
                    },
                  ),
                  // 视频序号
                  IgnorePointer(
                    child: Text(
                      '${_currentPageIndex + 1}/${videoList.length}',
                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showCategoryPicker() {
    final op = context.read<OnlineProvider>();
    CategoryPickerSheet.show(
      context,
      title: '切换视频分类',
      categories: op.videoCategories,
      currentId: op.currentCategoryId,
      onSelected: (category) => _switchCategory(category.id, category.name),
    );
  }

  /// 页内换分类：列表重开，播放器与页码归零
  Future<void> _switchCategory(String categoryId, String categoryName) async {
    final op = context.read<OnlineProvider>();
    if (!op.isStreaming && categoryId == op.currentCategoryId) return;
    await op.initVideoSwipeList(categoryId, categoryName: categoryName);
    if (!mounted) return;
    _players.disposeAll();
    setState(() {
      _currentPageIndex = 0;
      _hasInitialized = false;
      _isPlaying = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageController.hasClients && _pageController.page != 0) {
        _pageController.jumpToPage(0);
      }
    });
  }

  Future<void> _downloadCurrentVideo(List<String> videoList) async {
    if (_currentPageIndex >= videoList.length) return;
    final url = videoList[_currentPageIndex];
    ToastUtil.show(context, '开始下载...');
    final op = context.read<OnlineProvider>();
    final savedPath =
        await op.downloadVideo(url, op.currentCategoryName ?? '在线视频');
    if (!mounted) return;
    if (savedPath != null) {
      ToastUtil.show(context, '已下载到 $savedPath');
    } else {
      ToastUtil.show(context, '下载失败');
    }
  }

  void _showSessionList() {
    final op = context.read<OnlineProvider>();
    final items = op.sessionItems;
    final currentUrl =
        _currentPageIndex < op.videoUrlList.length
            ? op.videoUrlList[_currentPageIndex]
            : '';
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _SessionSheet(
        items: items,
        currentUrl: currentUrl,
      ),
    );
  }
}

/// 会话记录面板：与长视频选集面板同一套玻璃样式
class _SessionSheet extends StatelessWidget {
  const _SessionSheet({required this.items, required this.currentUrl});

  final List<SessionItem> items;
  final String currentUrl;

  @override
  Widget build(BuildContext context) {
    final colors = GlassPanelColors.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.62;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radiusXL),
          child: GlassContainer(
            decoration: GlassDecoration.strong,
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GlassPanelHeader(
                    title: '会话记录 (${items.length})',
                    onClose: () => Navigator.pop(context),
                  ),
                  if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      child: Text(
                        '暂无浏览记录',
                        style: TextStyle(color: colors.muted, fontSize: 13),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final item = items[items.length - 1 - index];
                          final isCurrent = item.url == currentUrl;
                          return GlassPanelTile(
                            selected: isCurrent,
                            icon: isCurrent
                                ? Icons.play_arrow_rounded
                                : Icons.visibility_outlined,
                            title: item.categoryName.isEmpty
                                ? '未命名分类'
                                : item.categoryName,
                            subtitle: item.url,
                            subtitleColor: colors.faint,
                            subtitleFontSize: 10,
                            trailingText: _formatTime(item.viewedAt),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatTime(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
}
