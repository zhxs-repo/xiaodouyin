import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/video_item.dart';
import '../../data/services/thumbnail_service.dart';

/// 视频海报卡片：缩略图 + 底部渐变 + 标题。
/// 本地短视频列表与文件夹视频页共用。
class VideoPosterCard extends StatelessWidget {
  final VideoItem video;
  final bool thumbnailEnabled;
  final String title;
  final int titleMaxLines;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const VideoPosterCard({
    super.key,
    required this.video,
    required this.thumbnailEnabled,
    required this.title,
    required this.onTap,
    this.titleMaxLines = 1,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.radiusM),
        child: Container(
          color: colorScheme.surfaceContainer,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (thumbnailEnabled)
                _VideoThumbnail(path: video.path)
              else
                Center(
                  child: Icon(
                    Icons.videocam_rounded,
                    color: colorScheme.onSurfaceVariant,
                    size: 32,
                  ),
                ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.7),
                      ],
                      stops: const [0.0, 0.5, 1.0],
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
                    ),
                    maxLines: titleMaxLines,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 视频海报网格：统一网格参数与缩略图逻辑。
class VideoPosterGrid extends StatelessWidget {
  final List<VideoItem> videos;
  final bool thumbnailEnabled;
  final int crossAxisCount;
  final String Function(VideoItem video) titleBuilder;
  final int titleMaxLines;
  final void Function(int index) onTap;
  final void Function(VideoItem video)? onLongPress;

  const VideoPosterGrid({
    super.key,
    required this.videos,
    required this.thumbnailEnabled,
    required this.crossAxisCount,
    required this.titleBuilder,
    required this.onTap,
    this.titleMaxLines = 1,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: const EdgeInsets.all(6),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        crossAxisSpacing: 6,
        mainAxisSpacing: 6,
        childAspectRatio: 9 / 13,
      ),
      itemCount: videos.length,
      itemBuilder: (context, index) {
        final video = videos[index];
        return VideoPosterCard(
          video: video,
          thumbnailEnabled: thumbnailEnabled,
          title: titleBuilder(video),
          titleMaxLines: titleMaxLines,
          onTap: () => onTap(index),
          onLongPress:
              onLongPress == null ? null : () => onLongPress!(video),
        );
      },
    );
  }
}

class _VideoThumbnail extends StatefulWidget {
  final String path;
  const _VideoThumbnail({required this.path});

  @override
  State<_VideoThumbnail> createState() => _VideoThumbnailState();
}

class _VideoThumbnailState extends State<_VideoThumbnail> {
  Future<Uint8List?>? _future;

  @override
  void initState() {
    super.initState();
    _future = context.read<ThumbnailService>().getThumbnail(widget.path);
  }

  @override
  void didUpdateWidget(covariant _VideoThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _future = context.read<ThumbnailService>().getThumbnail(widget.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            color: colorScheme.surfaceContainerHigh,
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                ),
              ),
            ),
          );
        }
        final bytes = snapshot.data;
        if (bytes == null) {
          return Center(
            child: Icon(
              Icons.videocam_rounded,
              color: colorScheme.onSurfaceVariant,
              size: 32,
            ),
          );
        }
        return Image.memory(
          bytes,
          fit: BoxFit.cover,
          cacheWidth: 200,
          errorBuilder: (_, _, _) => Center(
            child: Icon(
              Icons.videocam_rounded,
              color: colorScheme.onSurfaceVariant,
              size: 32,
            ),
          ),
        );
      },
    );
  }
}
