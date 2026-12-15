import 'dart:io';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

/// 本地与在线视频页共用的字幕加载逻辑。
class SubtitleService {
  static const List<String> extensions = [
    '.srt',
    '.ass',
    '.ssa',
    '.vtt',
    '.sub',
  ];

  /// 本地视频：优先同目录同名字幕，其次内封默认字幕轨。
  /// [clearExisting] 用于换集时先关闭上一集遗留外挂字幕。
  static Future<void> loadForLocalVideo(
    Player player,
    String videoPath, {
    bool clearExisting = false,
    bool Function()? isActive,
  }) async {
    if (clearExisting) {
      player.setSubtitleTrack(SubtitleTrack.no());
    }

    final videoFile = File(videoPath);
    final baseName = p.basenameWithoutExtension(videoFile.path);
    for (final ext in extensions) {
      final subtitlePath = p.join(videoFile.parent.path, '$baseName$ext');
      if (await File(subtitlePath).exists()) {
        if (isActive != null && !isActive()) return;
        player.setSubtitleTrack(SubtitleTrack.uri(subtitlePath));
        return;
      }
    }

    // 没有外挂字幕时等待播放器就绪，再选择内封默认字幕轨（5 秒超时保护）。
    final ready = await _waitUntilPlaying(player);
    if (!ready) return;
    if (isActive != null && !isActive()) return;
    applyDefaultEmbeddedTrack(player);
  }

  /// 在线视频：延迟等待轨道信息就绪后选择内封默认字幕轨。
  static Future<void> loadEmbeddedAfter(
    Duration delay,
    Player player, {
    bool Function()? isActive,
  }) async {
    await Future.delayed(delay);
    if (isActive != null && !isActive()) return;
    applyDefaultEmbeddedTrack(player);
  }

  static bool applyDefaultEmbeddedTrack(Player player) {
    final tracks = player.state.tracks.subtitle
        .where((track) => track.id != 'auto' && track.id != 'no')
        .toList();
    if (tracks.isEmpty) return false;
    final defaultTrack = tracks.firstWhere(
      (track) => track.isDefault == true,
      orElse: () => tracks.first,
    );
    player.setSubtitleTrack(defaultTrack);
    return true;
  }

  static Future<bool> _waitUntilPlaying(Player player) async {
    try {
      await player.stream.playing
          .firstWhere((playing) => playing)
          .timeout(const Duration(seconds: 5));
      return true;
    } catch (_) {
      return false;
    }
  }
}
