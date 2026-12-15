import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:preload_page_view/preload_page_view.dart';
import '../../providers/online_provider.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/toast_util.dart';
import '../player/player_widgets.dart';
import '../widgets/category_picker_sheet.dart';
import '../widgets/online_feed_widgets.dart';

/// 在线图片水平滑动页
class OnlineImageSwipePage extends StatefulWidget {
  const OnlineImageSwipePage({super.key});

  @override
  State<OnlineImageSwipePage> createState() => _OnlineImageSwipePageState();
}

class _OnlineImageSwipePageState extends State<OnlineImageSwipePage> {
  /// 桌面端默认 dragDevices 不含 mouse，这里补上（其余保持与默认一致）
  static const Set<PointerDeviceKind> _dragDevices = {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
  };

  final PreloadPageController _pageController = PreloadPageController();
  final Map<String, int> _reloadTicks = {};
  int _currentPageIndex = 0;
  bool _isDownloading = false;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _onPageChanged(int newIndex) {
    if (newIndex == _currentPageIndex) return;
    setState(() => _currentPageIndex = newIndex);
    context.read<OnlineProvider>().onImagePageChanged(newIndex);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Consumer<OnlineProvider>(
        builder: (context, op, _) {
          if (op.isLoading && op.imageUrlList.isEmpty) {
            return const OnlineLoadingView(label: '加载图片中...');
          }

          if (op.error != null && op.imageUrlList.isEmpty) {
            return OnlineErrorView(
              message: op.error!,
              onRetry: () => op.initImageSwipeList(
                op.currentImageCategoryId ??
                    AppConstants.defaultImageCategoryId,
                categoryName: op.currentImageCategoryName ?? '',
              ),
            );
          }

          final imageList = op.imageUrlList;
          if (imageList.isEmpty) return const SizedBox();

          return Stack(
            children: [
              _buildPageView(imageList),
              OnlineTopBar(
                categoryName: op.currentImageCategoryName ?? '',
                currentIndex: _currentPageIndex,
                totalCount: imageList.length,
              ),
              _buildRightActionBar(imageList, op.currentImageCategoryName ?? ''),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPageView(List<String> imageList) {
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(dragDevices: _dragDevices),
      child: PreloadPageView.builder(
        controller: _pageController,
        scrollDirection: Axis.horizontal,
        itemCount: imageList.length,
        // 预构建前后2页，新补的图一进列表就开始下载
        preloadPagesCount: 2,
        onPageChanged: _onPageChanged,
        itemBuilder: (context, index) => _buildImagePage(imageList[index]),
      ),
    );
  }

  Widget _buildImagePage(String url) {
    final tick = _reloadTicks[url] ?? 0;
    return SizedBox.expand(
      child: Center(
        child: KeyedSubtree(
          key: ValueKey('$url#$tick'),
          child: CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.contain,
            memCacheWidth: 1080,
            placeholder: (_, _) =>
                const Center(child: CircularProgressIndicator(color: Colors.white)),
            errorWidget: (_, _, _) => GestureDetector(
              onTap: () => setState(() => _reloadTicks[url] = tick + 1),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.broken_image, size: 80, color: Colors.white38),
                  const SizedBox(height: 8),
                  const Text('加载失败',
                      style: TextStyle(color: Colors.white54, fontSize: 13)),
                  const SizedBox(height: 4),
                  const Text('点击重试',
                      style: TextStyle(color: Colors.white38, fontSize: 12)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRightActionBar(List<String> imageList, String categoryName) {
    return Positioned(
      right: 12,
      bottom: MediaQuery.of(context).size.height * 0.32,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlayerSideButton(icon: Icons.swap_horiz, label: '切换', onTap: _showCategoryPicker),
          const SizedBox(height: 20),
          PlayerSideButton(
            icon: Icons.download,
            label: '下载',
            onTap: _isDownloading ? null : () => _downloadCurrentImage(imageList, categoryName),
            loading: _isDownloading,
          ),
        ],
      ),
    );
  }

  void _showCategoryPicker() {
    final op = context.read<OnlineProvider>();
    CategoryPickerSheet.show(
      context,
      title: '切换图片分类',
      categories: op.imageCategories,
      currentId: op.currentImageCategoryId,
      onSelected: (category) => _switchCategory(category.id, category.name),
    );
  }

  /// 页内换分类：列表重开，页码归零
  Future<void> _switchCategory(String categoryId, String categoryName) async {
    final op = context.read<OnlineProvider>();
    if (categoryId == op.currentImageCategoryId) return;
    await op.initImageSwipeList(categoryId, categoryName: categoryName);
    if (!mounted) return;
    setState(() => _currentPageIndex = 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageController.hasClients && _pageController.page != 0) {
        _pageController.jumpToPage(0);
      }
    });
  }

  Future<void> _downloadCurrentImage(
      List<String> imageList, String categoryName) async {
    if (_currentPageIndex >= imageList.length) return;
    final url = imageList[_currentPageIndex];
    setState(() => _isDownloading = true);
    final op = context.read<OnlineProvider>();
    final savedPath = await op.downloadImage(url, categoryName);
    if (!mounted) return;
    setState(() => _isDownloading = false);
    if (savedPath != null) {
      ToastUtil.show(context, '已保存到 $savedPath', type: ToastType.success);
    } else {
      ToastUtil.show(context, '下载失败', type: ToastType.error);
    }
  }
}
