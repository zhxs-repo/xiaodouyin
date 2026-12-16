import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:video_thumbnail/video_thumbnail.dart' as vt;
import '../../core/theme/app_theme.dart';
import '../../core/utils/device_performance.dart';

String _formatDuration(Duration d) {
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
}

const _tabular = [FontFeature.tabularFigures()];

/// 现代播放器进度条：缓冲条、拖动放大、时间/缩略图气泡、章节刻度。
class ModernProgressBar extends StatefulWidget {
  final Player? player;
  final double? width;
  final bool showTimeBubble;
  final String? videoPath;

  const ModernProgressBar({
    super.key,
    required this.player,
    this.width,
    this.showTimeBubble = true,
    this.videoPath,
  });

  @override
  State<ModernProgressBar> createState() => _ModernProgressBarState();
}

class _ModernProgressBarState extends State<ModernProgressBar> {
  static const int _maxThumbnailCache = 8;
  static const int _thumbnailSize = 160;
  static const int _maxCachedVideos = 12;
  static final LinkedHashMap<String, Map<int, Uint8List>> _globalCache =
      LinkedHashMap();

  final LinkedHashMap<int, Uint8List> _thumbCache = LinkedHashMap();
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffer = Duration.zero;
  bool _isDragging = false;
  bool _isHovering = false;
  double? _dragValue;
  double? _hoverValue;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<Duration>? _bufferSub;
  Player? _currentPlayer;
  List<Duration> _chapters = const [];
  int _chapterSeq = 0;
  int? _thumbnailRequestKey;
  Uint8List? _currentThumbnail;
  bool _isLoadingThumbnail = false;
  String? _currentVideoPath;

  @override
  void initState() {
    super.initState();
    _listenToPlayer();
    _currentVideoPath = widget.videoPath;
  }

  @override
  void didUpdateWidget(ModernProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.player != _currentPlayer) {
      _positionSub?.cancel();
      _durationSub?.cancel();
      _bufferSub?.cancel();
      _listenToPlayer();
    }
    if (widget.videoPath != _currentVideoPath) {
      _currentVideoPath = widget.videoPath;
      _currentThumbnail = null;
      _thumbCache.clear();
    }
  }

  void _listenToPlayer() {
    _currentPlayer = widget.player;
    _chapters = const [];
    final p = widget.player;
    if (p == null) return;
    _position = p.state.position;
    _duration = p.state.duration;
    _buffer = p.state.buffer;
    _positionSub = p.stream.position.listen((pos) {
      if (!_isDragging && mounted) setState(() => _position = pos);
    });
    _durationSub = p.stream.duration.listen((dur) {
      if (!mounted) return;
      // 时长跳变即 mpv 换了一个文件，章节列表才随文件头一起解析出来
      final switched =
          (dur.inMilliseconds - _duration.inMilliseconds).abs() > 1000;
      setState(() => _duration = dur);
      if (switched) _loadChapters();
    });
    _bufferSub = p.stream.buffer.listen((buf) {
      if (mounted) setState(() => _buffer = buf);
    });
    _loadChapters();
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _durationSub?.cancel();
    _bufferSub?.cancel();
    super.dispose();
  }

  double get _progress => _duration.inMilliseconds > 0
      ? (_isDragging
            ? (_dragValue ?? 0)
            : _position.inMilliseconds / _duration.inMilliseconds)
      : 0.0;

  double get _bufferProgress => _duration.inMilliseconds <= 0
      ? 0.0
      : (_buffer.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0);

  Duration _targetDuration(double v) => Duration(
    milliseconds: (v.clamp(0.0, 1.0) * _duration.inMilliseconds).round(),
  );

  /// 读取 mpv 的真实章节；大多数本地视频没有章节信息，此时不画刻度。
  Future<void> _loadChapters() async {
    final platform = widget.player?.platform;
    if (platform is! NativePlayer) return;
    final seq = ++_chapterSeq;
    var chapters = const <Duration>[];
    try {
      final decoded = jsonDecode(await platform.getProperty('chapter-list'));
      if (decoded is List) {
        chapters = [
          for (final e in decoded)
            if (e is Map && e['time'] is num)
              Duration(milliseconds: ((e['time'] as num) * 1000).round()),
        ];
      }
    } catch (_) {}
    if (!mounted || seq != _chapterSeq) return;
    setState(() => _chapters = chapters);
  }

  void _onPointerMove(PointerEvent e, double trackWidth) {
    final v = (e.localPosition.dx / trackWidth).clamp(0.0, 1.0);
    if (_isDragging) {
      setState(() => _dragValue = v);
      _maybeLoadThumbnail(_targetDuration(v));
    } else {
      setState(() => _hoverValue = v);
    }
  }

  /// 缩略图懒加载：长视频拖动时按需生成，带本地/全局 LRU 缓存。
  /// 低性能档位关闭，仅显示时间气泡。
  void _maybeLoadThumbnail(Duration position) {
    if (!DevicePerformance.profile.progressThumbnailsEnabled) return;
    final path = _currentVideoPath;
    if (path == null || path.isEmpty) return;
    if (_duration < const Duration(seconds: 30)) return;
    final key = position.inSeconds;
    final local = _globalCache[path];
    final cached = local?[key] ?? _thumbCache[key];
    if (cached != null) {
      _currentThumbnail = cached;
      _thumbnailRequestKey = key;
      return;
    }
    if (_thumbnailRequestKey == key && _isLoadingThumbnail) return;
    _thumbnailRequestKey = key;
    _isLoadingThumbnail = true;
    _loadThumbnail(path, key, position.inMilliseconds);
  }

  Future<void> _loadThumbnail(String path, int key, int timeMs) async {
    try {
      final data = await vt.VideoThumbnail.thumbnailData(
        video: path,
        imageFormat: vt.ImageFormat.JPEG,
        maxWidth: _thumbnailSize,
        maxHeight: (_thumbnailSize * 9 / 16).round(),
        timeMs: timeMs,
        quality: 50,
      );
      if (!mounted) return;
      if (data != null) {
        final cache = _globalCache.remove(path) ?? <int, Uint8List>{};
        cache[key] = data;
        while (cache.length > _maxThumbnailCache) {
          cache.remove(cache.keys.first);
        }
        _globalCache[path] = cache;
        while (_globalCache.length > _maxCachedVideos) {
          _globalCache.remove(_globalCache.keys.first);
        }
        if (_thumbnailRequestKey == key) {
          setState(() {
            _currentThumbnail = data;
            _isLoadingThumbnail = false;
          });
        }
      } else if (mounted) {
        setState(() => _isLoadingThumbnail = false);
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingThumbnail = false);
    }
  }

  void _resetDrag() {
    _isDragging = false;
    _dragValue = null;
    _currentThumbnail = null;
    _thumbnailRequestKey = null;
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final showBubble = widget.showTimeBubble && (_isDragging || _isHovering);
    final bubbleValue = _isDragging ? (_dragValue ?? 0.0) : (_hoverValue ?? 0.0);
    final showFullTrack = _isDragging || _isHovering;
    final isWide = widget.width != null && widget.width! > 480;
    final showThumbnail = _isDragging && _currentThumbnail != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final trackWidth = constraints.maxWidth;
        return MouseRegion(
          onEnter: (_) => setState(() => _isHovering = true),
          onExit: (_) => setState(() => _isHovering = false),
          onHover: (e) => _onPointerMove(e, trackWidth),
          // Listener 不进手势竞技场，用 opaque + 空 onTap 吃掉点击，
          // 避免穿透到外层的"点画面切播放/暂停"。
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: Listener(
              onPointerDown: (e) {
                setState(() {
                  _isDragging = true;
                  _dragValue =
                      (e.localPosition.dx / trackWidth).clamp(0.0, 1.0);
                });
                _maybeLoadThumbnail(_targetDuration(_dragValue ?? 0));
              },
              onPointerMove: (e) => _onPointerMove(e, trackWidth),
              onPointerUp: (e) {
                if (!_isDragging) return;
                final v = (e.localPosition.dx / trackWidth).clamp(0.0, 1.0);
                widget.player?.seek(_targetDuration(v));
                setState(_resetDrag);
              },
              onPointerCancel: (_) => setState(_resetDrag),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isWide) ...[
                    _TopRow(
                      position: _position,
                      duration: _duration,
                      showTarget: _isDragging,
                      target: _targetDuration(bubbleValue),
                    ),
                    const SizedBox(height: 6),
                  ],
                  Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.centerLeft,
                    children: [
                      _trackBar(Colors.white.withValues(alpha: 0.18), 1, showFullTrack),
                      FractionallySizedBox(
                        widthFactor: _bufferProgress,
                        child: _trackBar(
                          Colors.white.withValues(alpha: 0.32),
                          1,
                          showFullTrack,
                        ),
                      ),
                      FractionallySizedBox(
                        widthFactor: _progress.clamp(0.0, 1.0),
                        child: _trackBar(primary, 1, showFullTrack),
                      ),
                      if (showFullTrack)
                        Positioned(
                          left: (_progress.clamp(0.0, 1.0) * trackWidth) - 7,
                          child: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: primary,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: primary.withValues(alpha: 0.4),
                                  blurRadius: 6,
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (_chapters.isNotEmpty)
                        for (final c in _chapters)
                          Positioned(
                            left: (_duration.inMilliseconds > 0
                                    ? (c.inMilliseconds /
                                              _duration.inMilliseconds)
                                          .clamp(0.0, 1.0)
                                    : 0.0) *
                                    trackWidth -
                                1,
                            top: -3,
                            bottom: -3,
                            child: Container(
                              width: 2,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(1),
                              ),
                            ),
                          ),
                      if (showBubble)
                        Positioned(
                          left: ((bubbleValue.clamp(0.0, 1.0) * trackWidth)
                                      .clamp(0.0, trackWidth - 60)) -
                              28,
                          top: showThumbnail ? -110 : -36,
                          child: showThumbnail
                              ? _ThumbnailBubble(
                                  imageData: _currentThumbnail!,
                                  duration: _targetDuration(bubbleValue),
                                  isLoading: _isLoadingThumbnail,
                                )
                              : _TimeBubble(duration: _targetDuration(bubbleValue)),
                        ),
                    ],
                  ),
                  if (!isWide) ...[
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _formatDuration(_position),
                          style: _labelStyle,
                        ),
                        Text(
                          _formatDuration(_duration),
                          style: _labelStyle,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _trackBar(Color color, double opacity, bool expanded) => AnimatedContainer(
    duration: AppTheme.durFast,
    height: expanded ? 6 : 4,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(3),
    ),
  );

  static const TextStyle _labelStyle = TextStyle(
    color: Color(0xBFFFFFFF),
    fontSize: 11,
    fontFeatures: _tabular,
  );
}

class _TopRow extends StatelessWidget {
  final Duration position;
  final Duration duration;
  final bool showTarget;
  final Duration target;

  const _TopRow({
    required this.position,
    required this.duration,
    required this.showTarget,
    required this.target,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = TextStyle(
      color: Color(0xD9FFFFFF),
      fontSize: 12,
      fontFeatures: _tabular,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(_formatDuration(showTarget ? target : position), style: style),
        Text(
          showTarget
              ? '${_formatDuration(duration - target)} 剩余'
              : _formatDuration(duration),
          style: style.copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _TimeBubble extends StatelessWidget {
  final Duration duration;
  const _TimeBubble({required this.duration});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: GlassContainer(
        decoration: GlassDecoration.strong.copyWith(
          borderRadius: BorderRadius.circular(AppTheme.radiusS),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(
          _formatDuration(duration),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            fontFeatures: _tabular,
          ),
        ),
      ),
    );
  }
}

/// 缩略图气泡（拖动长视频时显示）
class _ThumbnailBubble extends StatelessWidget {
  final Uint8List imageData;
  final Duration duration;
  final bool isLoading;

  const _ThumbnailBubble({
    required this.imageData,
    required this.duration,
    required this.isLoading,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: GlassContainer(
        decoration: GlassDecoration.strong.copyWith(
          borderRadius: BorderRadius.circular(AppTheme.radiusS),
        ),
        padding: const EdgeInsets.all(4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Image.memory(
                    imageData,
                    width: 160,
                    height: 90,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
                  if (isLoading)
                    const Positioned.fill(
                      child: ColoredBox(
                        color: Color(0x66000000),
                        child: Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Text(
                _formatDuration(duration),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  fontFeatures: _tabular,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
