import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// 单个缓存播放器条目：播放器 + 视频控制器 + 可选错误状态。
class PlayerCacheEntry {
  final Player player;
  final VideoController controller;
  StreamSubscription<String>? errorSubscription;
  String? error;

  PlayerCacheEntry(this.player, this.controller);
}

/// 滑动视频页共用的 LRU 播放器池。
///
/// [K] 为缓存键：本地短视频用视频路径，在线视频用页面索引。
/// 播放器创建后立即暂停，仅由页面显式播放，避免预加载页产生多路音频。
class PlayerPool<K> {
  PlayerPool({
    required this.maxCacheSize,
    required this.mediaOf,
    this.onEntryCreated,
    this.onErrorChanged,
  });

  final int maxCacheSize;

  /// 由缓存键解析媒体地址；返回 null/空串表示当前不可创建。
  final String? Function(K key) mediaOf;

  /// 播放器创建并 open 后回调，用于加载字幕等页面级初始化。
  final void Function(K key, PlayerCacheEntry entry)? onEntryCreated;

  /// 传入后监听播放器错误流，并在错误状态变化时通知页面。
  final void Function(K key, String? error)? onErrorChanged;

  final Map<K, PlayerCacheEntry> _entries = {};
  final List<K> _accessOrder = [];
  final Set<K> _disposing = {};

  int get length => _entries.length;
  Iterable<K> get keys => _entries.keys;
  Iterable<PlayerCacheEntry> get values => _entries.values;

  PlayerCacheEntry? operator [](K key) => _entries[key];

  PlayerCacheEntry? getOrCreate(K key) {
    final existing = _entries[key];
    if (existing != null) {
      _touch(key);
      return existing;
    }

    final media = mediaOf(key);
    if (media == null || media.isEmpty) return null;

    try {
      final player = Player(configuration: const PlayerConfiguration());
      final controller = VideoController(player);
      final entry = PlayerCacheEntry(player, controller);
      _entries[key] = entry;
      _touch(key);
      if (onErrorChanged != null) {
        entry.errorSubscription = player.stream.error.listen((message) {
          entry.error = message.isEmpty ? null : message;
          onErrorChanged!(key, entry.error);
        });
      }
      player.open(Media(media));
      // 关键：open 后立即暂停，防止预加载页自动播放产生多音频。
      player.pause();
      onEntryCreated?.call(key, entry);
      _enforceCacheLimit();
      return entry;
    } catch (e) {
      debugPrint('创建播放器失败 key=$key: $e');
      return null;
    }
  }

  /// 管理滑动窗口：仅保留当前位置前后各一个播放器，当前页优先创建。
  Future<void> manageWindow(int currentPage, List<K> keyList) async {
    if (keyList.isEmpty) return;
    final windowStart = (currentPage - 1).clamp(0, keyList.length - 1);
    final windowEnd = (currentPage + 1).clamp(0, keyList.length - 1);
    final windowKeys = keyList.sublist(windowStart, windowEnd + 1).toSet();

    final keysToRemove =
        _entries.keys.where((key) => !windowKeys.contains(key)).toList();
    for (final key in keysToRemove) {
      remove(key);
    }

    if (currentPage < keyList.length) {
      getOrCreate(keyList[currentPage]);
      if (windowStart < currentPage) {
        getOrCreate(keyList[windowStart]);
      }
      if (windowEnd > currentPage) {
        getOrCreate(keyList[windowEnd]);
      }
    }
  }

  /// 快速滑动时销毁除目标页外的所有播放器。
  void retainOnly(K? key) {
    final keysToRemove = _entries.keys.where((k) => k != key).toList();
    for (final k in keysToRemove) {
      remove(k);
    }
  }

  void remove(K key) {
    if (_disposing.contains(key)) return;
    _disposing.add(key);

    try {
      final entry = _entries.remove(key);
      _accessOrder.remove(key);
      if (entry != null) {
        entry.errorSubscription?.cancel();
        try {
          entry.player.pause();
        } catch (_) {}
        entry.player.dispose();
      }
    } finally {
      _disposing.remove(key);
    }
  }

  void pauseAll() {
    for (final entry in _entries.values) {
      try {
        entry.player.pause();
      } catch (_) {}
    }
  }

  void disposeAll() {
    for (final entry in _entries.values) {
      entry.errorSubscription?.cancel();
      try {
        entry.player.dispose();
      } catch (_) {}
    }
    _entries.clear();
    _accessOrder.clear();
    _disposing.clear();
  }

  void _touch(K key) {
    _accessOrder
      ..remove(key)
      ..add(key);
  }

  void _enforceCacheLimit() {
    while (_entries.length > maxCacheSize && _accessOrder.isNotEmpty) {
      remove(_accessOrder.first);
    }
  }
}
