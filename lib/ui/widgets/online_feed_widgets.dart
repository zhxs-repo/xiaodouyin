import 'package:flutter/material.dart';

/// 在线内容页加载态
class OnlineLoadingView extends StatelessWidget {
  final String label;

  const OnlineLoadingView({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: Colors.white),
          const SizedBox(height: 16),
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 16),
          ),
        ],
      ),
    );
  }
}

/// 在线内容页错误态
class OnlineErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const OnlineErrorView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.red, size: 48),
            const SizedBox(height: 16),
            Text(
              message,
              style: const TextStyle(color: Colors.redAccent, fontSize: 16),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 在线滑动页顶栏：返回、分类名、页码，可附加右侧按钮。
class OnlineTopBar extends StatelessWidget {
  final String categoryName;
  final int currentIndex;
  final int totalCount;
  final Widget trailing;

  const OnlineTopBar({
    super.key,
    required this.categoryName,
    required this.currentIndex,
    required this.totalCount,
    this.trailing = const SizedBox(width: 8),
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: () => Navigator.pop(context),
              ),
              Expanded(
                child: IgnorePointer(
                  child: Text(
                    categoryName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              IgnorePointer(
                child: Text(
                  '${currentIndex + 1}/$totalCount',
                  style: const TextStyle(color: Colors.white54, fontSize: 14),
                ),
              ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}
